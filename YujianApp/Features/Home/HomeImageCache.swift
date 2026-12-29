import os
import SwiftUI
import UIKit
import ImageIO

/// Only decoded pixels are shared. Registration and mask authorization are
/// rechecked by NativePhoto for each record. Cropping happens after lookup.
actor HomeImageCache {
    static let shared = HomeImageCache()
    private let cache = NSCache<NSString, CGImage>()
    init() {
        cache.totalCostLimit = 48 * 1024 * 1024
        cache.countLimit = 16
    }
    func purge() { cache.removeAllObjects() }
    private func save(_ image: CGImage, key: NSString) -> CGImage {
        if !Task.isCancelled {
            let cost = image.bytesPerRow * image.height
            os_signpost(.event, log: CatchMetrics.log, name: "ImageDecoded", "bytes=%ld", cost)
            cache.setObject(image, forKey: key, cost: cost)
        }
        return image
    }
    func asset(_ name: String) -> CGImage? {
        guard let revision = Self.revisions[name] else { return nil }
        let key = (revision + "|original|full|sRGB") as NSString
        if let hit = cache.object(forKey: key) {
            os_signpost(.event, log: CatchMetrics.log, name: "ImageHit")
            return hit
        }
        guard !Task.isCancelled, let image = UIImage(named: "R1_" + name),
              let decoded = image.preparingForDisplay()?.cgImage ?? image.cgImage else { return nil }
        return save(decoded, key: key)
    }
    func cachedPhoto(_ key: String) -> CGImage? {
        guard !Task.isCancelled, let hit = cache.object(forKey: key as NSString) else { return nil }
        os_signpost(.event, log: CatchMetrics.log, name: "VerifiedImageHit")
        return hit
    }
    func photo(_ data: Data, digest: String, target: Int, version: String?) -> CGImage? {
        let key = (version ?? "bytes|\(digest)|\(target)|upright|full|v1") as NSString
        if let hit = cache.object(forKey: key) {
            os_signpost(.event, log: CatchMetrics.log, name: "ImageHit")
            return hit
        }
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithData(data as CFData,nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: target,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source,0,options as CFDictionary) else { return nil }
        return save(image, key: key)
    }
    private static let revisions = [
        "clean": "efd94eefd61557eac9a14da4b10d92271cdc8b90fb92a3f9ed7e7030e0140cc4",
        "lake": "d0286b4899bf394091c68b628ac33025b2d1090cbff9ce9ed1acf8249c2d1f3e",
        "aqua": "ac952df344cb0ac7bc5f4564aa3a4124e837f5f2a19bdae5c8099e49bdaa998f",
        "calm": "e454f9b86d68bd79aa0b34ec6b62e6c16e850bdfb20895be225fb9960c64aec6",
        "shutter": "cf3b45c06c49f6ded20fc26b1f715b869bcb66642017ec57a26d414dd65f7e45",
        "dawn_title": "f4d40c269e4e3712388c815ffed91b19aca8ea31a0e37b80c95cda82a84034f7",
        "brand_stroke": "5be0cc462a8410eca886436723ac686cea53174e0f738965b12d51885dc2e2c1",
        "brand_wordmark": "02bb3e5919eb102384bcec7d069de8b9578d2469e8c76c22fe7de3c87d3f358f",
    ]
}
