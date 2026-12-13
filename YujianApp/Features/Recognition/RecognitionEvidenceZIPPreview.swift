import Foundation
import SwiftUI

struct RecognitionEvidenceZIPContents: Equatable {
    let attemptID: String
    let photoSHA256: String
    let fileNames: [String]

    static func read(from url: URL, expectedAttemptID: String) throws -> Self {
        let hasScopedAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasScopedAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        let data = try Data(contentsOf: url)
        return try read(data: data, expectedAttemptID: expectedAttemptID)
    }

    static func read(data: Data, expectedAttemptID: String) throws -> Self {
        guard data.count >= 22, data.count <= 64 * 1_024 * 1_024 else {
            throw ZIPPreviewError.invalidArchive
        }
        let searchStart = max(0, data.count - (22 + Int(UInt16.max)))
        var endRecordOffset = data.count - 22
        while endRecordOffset >= searchStart,
              try readUInt32(data, at: endRecordOffset) != 0x0605_4b50 {
            endRecordOffset -= 1
        }
        guard endRecordOffset >= searchStart else {
            throw ZIPPreviewError.invalidArchive
        }

        let entriesOnDisk = try readUInt16(data, at: endRecordOffset + 8)
        let totalEntries = try readUInt16(data, at: endRecordOffset + 10)
        guard entriesOnDisk == totalEntries else { throw ZIPPreviewError.invalidArchive }
        let entryCount = Int(try readUInt16(data, at: endRecordOffset + 10))
        let directorySize = Int(try readUInt32(data, at: endRecordOffset + 12))
        let directoryOffset = Int(try readUInt32(data, at: endRecordOffset + 16))
        guard entryCount > 0, entryCount <= 512,
              directoryOffset >= 0, directorySize >= 0,
              directoryOffset + directorySize <= endRecordOffset
        else {
            throw ZIPPreviewError.invalidArchive
        }

        var names: [String] = []
        var manifestPayload: Data?
        var cursor = directoryOffset
        for _ in 0..<entryCount {
            guard try readUInt32(data, at: cursor) == 0x0201_4b50 else {
                throw ZIPPreviewError.invalidArchive
            }
            let compressionMethod = try readUInt16(data, at: cursor + 10)
            let compressedSize = Int(try readUInt32(data, at: cursor + 20))
            let uncompressedSize = Int(try readUInt32(data, at: cursor + 24))
            let nameLength = Int(try readUInt16(data, at: cursor + 28))
            let extraLength = Int(try readUInt16(data, at: cursor + 30))
            let commentLength = Int(try readUInt16(data, at: cursor + 32))
            let localHeaderOffset = Int(try readUInt32(data, at: cursor + 42))
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLength
            guard nameLength > 0, nameEnd <= directoryOffset + directorySize,
                  let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8),
                  !name.hasPrefix("/"), !name.split(separator: "/").contains("..")
            else {
                throw ZIPPreviewError.invalidArchive
            }
            names.append(name)

            if name == "manifest.json" {
                guard compressionMethod == 0,
                      compressedSize == uncompressedSize,
                      uncompressedSize <= 1_048_576,
                      try readUInt32(data, at: localHeaderOffset) == 0x0403_4b50
                else {
                    throw ZIPPreviewError.invalidArchive
                }
                let localNameLength = Int(try readUInt16(data, at: localHeaderOffset + 26))
                let localExtraLength = Int(try readUInt16(data, at: localHeaderOffset + 28))
                let payloadStart = localHeaderOffset + 30 + localNameLength + localExtraLength
                let payloadEnd = payloadStart + uncompressedSize
                guard payloadStart >= 0, payloadEnd <= data.count else {
                    throw ZIPPreviewError.invalidArchive
                }
                manifestPayload = data.subdata(in: payloadStart..<payloadEnd)
            }
            cursor = nameEnd + extraLength + commentLength
            guard cursor <= directoryOffset + directorySize else {
                throw ZIPPreviewError.invalidArchive
            }
        }

        guard let manifestPayload,
              let manifest = try JSONSerialization.jsonObject(with: manifestPayload) as? [String: Any],
              let attemptID = manifest["attempt_id"] as? String,
              attemptID.lowercased() == expectedAttemptID.lowercased(),
              let photoSHA256 = manifest["photo_sha256"] as? String,
              photoSHA256.count == 64,
              names.contains("result_summary.json")
        else {
            throw ZIPPreviewError.mismatchedEvidence
        }
        return Self(attemptID: attemptID, photoSHA256: photoSHA256, fileNames: names.sorted())
    }

    private static func readUInt16(_ data: Data, at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { throw ZIPPreviewError.invalidArchive }
        return UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw ZIPPreviewError.invalidArchive }
        return UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }

    private enum ZIPPreviewError: Error {
        case invalidArchive
        case mismatchedEvidence
    }
}

struct RecognitionEvidenceZIPPreview: View {
    let contents: RecognitionEvidenceZIPContents

    var body: some View {
        NavigationStack {
            List {
                Section("本次识别") {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("识别编号")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(contents.attemptID)
                            .font(.caption.monospaced())
                            .accessibilityIdentifier("evidence-zip-attempt-id")
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("照片 SHA-256")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(contents.photoSHA256)
                            .font(.caption2.monospaced())
                            .accessibilityIdentifier("evidence-zip-photo-sha")
                    }
                }

                Section("Evidence ZIP 内容") {
                    ForEach(contents.fileNames, id: \.self) { name in
                        Text(name)
                            .font(.subheadline.monospaced())
                    }
                }
            }
            .navigationTitle("Evidence ZIP 已打开")
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("evidence-zip-preview")
        }
    }
}
