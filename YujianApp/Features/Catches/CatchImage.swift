import CryptoKit
import SwiftUI
import os

enum CatchMetrics {
    static let log = OSLog(subsystem: "com.yujian.ai.ios", category: .pointsOfInterest)
    static func measure<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        let id = OSSignpostID(log: log)
        os_signpost(.begin, log: log, name: name, signpostID: id)
        defer { os_signpost(.end, log: log, name: name, signpostID: id) }
        return try body()
    }
}

extension HomeImageCache {
    // The cache actor serializes file reads and ImageIO decodes. Never use these pixels for inference.
    func displayPhoto(file: String?, data: Data?, digest: String?, pixels: Int) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return CatchMetrics.measure("DisplayPhoto") {
            var bytes = data
            let source = data == nil ? CatchPhotoStorage.fileURL(for: file) : nil
            func stamp() -> String? {
                guard let source, let digest else { return nil }
                return PhotoVersion.key(source, digest: digest, pixels: pixels)
            }
            let version = stamp()
            if let version, let image = cachedPhoto(version), version == stamp() { return image }
            if let url = source {
                bytes = try? Data(contentsOf: url)
            }
            guard let bytes, !Task.isCancelled else { return nil }
            let actual = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            guard digest == nil || digest == actual else { return nil }
            guard !Task.isCancelled, version == stamp() else { return nil }
            return photo(bytes, digest: actual, target: pixels, version: version)
        }
    }
}

struct CatchImage: View {
    var file: String? = nil
    var data: Data? = nil
    let digest: String?
    var thumbnail = false
    @Environment(\.displayScale) private var scale
    @State private var result: (Key, CGImage?)?
    private struct Key: Hashable {
        let file: String?
        let digest: String?
        let pixels: Int
    }
    var body: some View {
        let key = Key(file: file, digest: digest, pixels: Int((thumbnail ? 136 : 1024) * scale))
        Group {
            if let (loaded, image) = result, loaded == key {
                if let image {
                    Image(decorative: image, scale: scale).resizable()
                        .aspectRatio(contentMode: thumbnail ? .fill : .fit)
                } else {
                    Image(systemName: "fish.fill").foregroundStyle(AppPalette.deepLake)
                        .accessibilityLabel(file == nil && data == nil ? "无照片" : "照片无法读取")
                }
            } else {
                ProgressView()
            }
        }
        .task(id: key) {
            let image = await HomeImageCache.shared.displayPhoto(
                file: file, data: data, digest: digest, pixels: key.pixels)
            guard !Task.isCancelled else { return }
            result = (key, image)
        }
        .onDisappear { result = nil }
    }
}
