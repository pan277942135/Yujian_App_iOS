import Foundation

/// Call under CatchWriter. A hard link publishes a fully validated inode without replacing any prior file.
enum ExclusivePhoto {
    static func publish(_ data: Data, to destination: URL, verify: (URL) throws -> Void) throws {
        let manager = FileManager.default
        if !manager.fileExists(atPath: destination.path) {
            let temporary = destination.deletingLastPathComponent()
                .appendingPathComponent(UUID().uuidString + ".pending")
            try data.write(to: temporary, options: .withoutOverwriting)
            defer { try? manager.removeItem(at: temporary) }
            try verify(temporary)
            try manager.linkItem(at: temporary, to: destination)
        }
        try verify(destination)
    }
}
