import CryptoKit
import ImageIO
import Foundation

enum CatchPhotoStorage {
    enum StorageError: LocalizedError {
        case applicationSupportUnavailable
        case unsafeFileName

        var errorDescription: String? {
            switch self {
            case .applicationSupportUnavailable:
                "无法访问本地照片存储。"
            case .unsafeFileName:
                "鱼获照片路径无效。"
            }
        }
    }

    static func verify(_ url: URL, digest: String) throws -> Data {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: 64,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) != nil else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }

    static func save(_ data: Data, clientRecordID: String, digest: String) throws -> String {
        guard UUID(uuidString: clientRecordID) != nil else { throw StorageError.unsafeFileName }
        guard let root = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw StorageError.applicationSupportUnavailable
        }

        let directory = root.appendingPathComponent("FishCatchPhotos", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let fileName = "\(clientRecordID).image"
        let fileURL = directory.appendingPathComponent(fileName, isDirectory: false)
        try ExclusivePhoto.publish(data, to: fileURL) { url in
            _ = try verify(url, digest: digest)
        }
        return fileName
    }

    static func fileURL(for fileName: String?) -> URL? {
        guard let fileName,
              fileName.hasSuffix(".image"), fileName.count > 6,
              URL(fileURLWithPath: fileName).lastPathComponent == fileName,
              let root = FileManager.default.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
              ).first
        else {
            return nil
        }

        return root
            .appendingPathComponent("FishCatchPhotos", isDirectory: true)
            .appendingPathComponent(fileName, isDirectory: false)
    }

    static func remove(fileName: String?) {
        guard let url = fileURL(for: fileName) else { return }
        try? FileManager.default.removeItem(at: url)
        try? FileManager.default.removeItem(at: url.appendingPathExtension("contour-v1"))
        try? FileManager.default.removeItem(at: url.appendingPathExtension("identity-v1"))
    }
}
