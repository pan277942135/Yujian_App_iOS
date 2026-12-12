import Foundation

public struct RecognitionEvidenceFile: Sendable {
    public let path: String
    public let contents: Data

    public init(path: String, contents: Data) {
        self.path = path
        self.contents = contents
    }
}

public enum RecognitionEvidenceArchiveError: Error, Equatable {
    case emptyArchive
    case invalidPath
    case duplicatePath
    case tooManyFiles
    case fileTooLarge
    case archiveTooLarge
}

/// Builds a standards-compliant ZIP archive using stored entries. Diagnostics
/// are already compact JSON, so compression adds little value and no dependency.
public enum RecognitionEvidenceArchive {
    private static let maximumArchiveSize = 64 * 1_024 * 1_024

    private struct CentralDirectoryEntry {
        let pathBytes: Data
        let checksum: UInt32
        let fileSize: UInt32
        let localHeaderOffset: UInt32
    }

    public static func make(files: [RecognitionEvidenceFile]) throws -> Data {
        guard !files.isEmpty else {
            throw RecognitionEvidenceArchiveError.emptyArchive
        }
        guard files.count <= Int(UInt16.max) else {
            throw RecognitionEvidenceArchiveError.tooManyFiles
        }
        let paths = files.map(\.path)
        guard Set(paths).count == paths.count else {
            throw RecognitionEvidenceArchiveError.duplicatePath
        }

        var archive = Data()
        var centralEntries: [CentralDirectoryEntry] = []
        for file in files {
            guard isSafeRelativePath(file.path) else {
                throw RecognitionEvidenceArchiveError.invalidPath
            }
            guard file.contents.count <= maximumArchiveSize,
                  archive.count <= maximumArchiveSize,
                  file.contents.count <= maximumArchiveSize - archive.count
            else {
                throw RecognitionEvidenceArchiveError.fileTooLarge
            }
            let pathBytes = Data(file.path.utf8)
            guard pathBytes.count <= Int(UInt16.max) else {
                throw RecognitionEvidenceArchiveError.invalidPath
            }
            let checksum = crc32(file.contents)
            let fileSize = UInt32(file.contents.count)
            let headerOffset = UInt32(archive.count)

            archive.appendLE(UInt32(0x0403_4b50))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0x0800))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0x0021))
            archive.appendLE(checksum)
            archive.appendLE(fileSize)
            archive.appendLE(fileSize)
            archive.appendLE(UInt16(pathBytes.count))
            archive.appendLE(UInt16(0))
            archive.append(pathBytes)
            archive.append(file.contents)
            guard archive.count <= maximumArchiveSize else {
                throw RecognitionEvidenceArchiveError.archiveTooLarge
            }

            centralEntries.append(CentralDirectoryEntry(
                pathBytes: pathBytes,
                checksum: checksum,
                fileSize: fileSize,
                localHeaderOffset: headerOffset
            ))
        }

        guard archive.count <= Int(UInt32.max) else {
            throw RecognitionEvidenceArchiveError.archiveTooLarge
        }
        let centralDirectoryOffset = UInt32(archive.count)
        for entry in centralEntries {
            archive.appendLE(UInt32(0x0201_4b50))
            archive.appendLE(UInt16(0x0314))
            archive.appendLE(UInt16(20))
            archive.appendLE(UInt16(0x0800))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0x0021))
            archive.appendLE(entry.checksum)
            archive.appendLE(entry.fileSize)
            archive.appendLE(entry.fileSize)
            archive.appendLE(UInt16(entry.pathBytes.count))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt16(0))
            archive.appendLE(UInt32(0))
            archive.appendLE(entry.localHeaderOffset)
            archive.append(entry.pathBytes)
        }
        guard archive.count <= Int(UInt32.max) else {
            throw RecognitionEvidenceArchiveError.archiveTooLarge
        }
        let centralDirectorySize = UInt32(archive.count) - centralDirectoryOffset
        archive.appendLE(UInt32(0x0605_4b50))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(0))
        archive.appendLE(UInt16(centralEntries.count))
        archive.appendLE(UInt16(centralEntries.count))
        archive.appendLE(centralDirectorySize)
        archive.appendLE(centralDirectoryOffset)
        archive.appendLE(UInt16(0))
        return archive
    }

    private static func isSafeRelativePath(_ path: String) -> Bool {
        guard !path.isEmpty,
              !path.hasPrefix("/"),
              !path.contains("\\"),
              path.utf8.allSatisfy({ $0 >= 0x20 })
        else {
            return false
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        return components.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var checksum: UInt32 = 0xffff_ffff
        for byte in data {
            checksum ^= UInt32(byte)
            for _ in 0..<8 {
                checksum = checksum & 1 == 1
                    ? (checksum >> 1) ^ 0xedb8_8320
                    : checksum >> 1
            }
        }
        return ~checksum
    }
}

private extension Data {
    mutating func appendLE<T: FixedWidthInteger>(_ value: T) {
        var littleEndian = value.littleEndian
        Swift.withUnsafeBytes(of: &littleEndian) { bytes in
            append(contentsOf: bytes)
        }
    }
}
