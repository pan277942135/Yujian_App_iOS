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

    static func save(_ data: Data, clientRecordID: String) throws -> String {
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
        try data.write(to: fileURL, options: .atomic)
        return fileName
    }

    static func fileURL(for fileName: String?) -> URL? {
        guard let fileName,
              !fileName.isEmpty,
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
