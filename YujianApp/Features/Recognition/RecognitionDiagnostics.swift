import CryptoKit
import Foundation
import Darwin
import Darwin.Mach
import YujianDomain

struct RecognitionTimingContext: Sendable {
    let sessionID: UUID
    let attemptID: UUID
    let imageID: String
    let photoSHA256: String
    let sourceSHA: String?
    let detectorModelVersion: String?
    let detectorModelSHA256: String?
    let classifierModelVersion: String?
    let classifierModelSHA256: String?
    let runtimeVersion: String?

    init(
        sessionID: UUID,
        attemptID: UUID,
        imageID: String,
        photoSHA256: String,
        detectorModelVersion: String? = nil,
        detectorModelSHA256: String? = nil,
        classifierModelVersion: String? = nil,
        classifierModelSHA256: String? = nil,
        runtimeVersion: String? = nil
    ) {
        self.sessionID = sessionID
        self.attemptID = attemptID
        self.imageID = imageID
        self.photoSHA256 = photoSHA256
        sourceSHA = RecognitionBuildIdentity.sourceSHA
        self.detectorModelVersion = detectorModelVersion
        self.detectorModelSHA256 = detectorModelSHA256
        self.classifierModelVersion = classifierModelVersion
        self.classifierModelSHA256 = classifierModelSHA256
        self.runtimeVersion = runtimeVersion
    }

    init(
        attempt: RecognitionAttempt,
        detectorModelVersion: String? = nil,
        detectorModelSHA256: String? = nil,
        classifierModelVersion: String? = nil,
        classifierModelSHA256: String? = nil,
        runtimeVersion: String? = nil
    ) {
        sessionID = attempt.sessionID
        attemptID = attempt.attemptID
        imageID = attempt.photo.imageID
        photoSHA256 = attempt.photo.imageSHA256
        sourceSHA = RecognitionBuildIdentity.sourceSHA
        self.detectorModelVersion = detectorModelVersion
        self.detectorModelSHA256 = detectorModelSHA256
        self.classifierModelVersion = classifierModelVersion
        self.classifierModelSHA256 = classifierModelSHA256
        self.runtimeVersion = runtimeVersion
    }
}

enum RecognitionBuildIdentity {
    static var sourceSHA: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "YUJIAN_SOURCE_SHA") as? String,
              value.count == 40,
              value.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else {
            return nil
        }
        return value
    }
}

enum RecognitionDiagnostics {
    private static let diagnosticsDirectoryURL: URL? = {
        guard let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        return supportDirectory
            .appendingPathComponent("Yujian", isDirectory: true)
            .appendingPathComponent("Diagnostics", isDirectory: true)
    }()
    private static let recorder = diagnosticsDirectoryURL.map {
        RecognitionTimingRecorder(fileURL: $0.appendingPathComponent("recognition-timing.jsonl"))
    }
    private static let memoryRecorder = diagnosticsDirectoryURL.map {
        RecognitionMemoryRecorder(fileURL: $0.appendingPathComponent("memory-samples.jsonl"))
    }

    static func record(
        context: RecognitionTimingContext,
        modelVersion: String,
        stage: RecognitionStage,
        startedAt: RecognitionTimepoint,
        endedAt: RecognitionTimepoint,
        status: RecognitionTimingStatus = .success,
        failureReason: RecognitionFailureReason? = nil
    ) async {
        guard let recorder,
              let record = try? RecognitionTimingRecord(
                sessionID: context.sessionID,
                attemptID: context.attemptID,
                imageID: context.imageID,
                photoSHA256: context.photoSHA256,
                modelVersion: modelVersion,
                stage: stage,
                startTime: startedAt.wallClock,
                endTime: endedAt.wallClock,
                status: status,
                failureReason: failureReason,
                durationMilliseconds: startedAt.durationMilliseconds(until: endedAt),
                sourceSHA: context.sourceSHA,
                detectorModelVersion: context.detectorModelVersion,
                detectorModelSHA256: context.detectorModelSHA256,
                classifierModelVersion: context.classifierModelVersion,
                classifierModelSHA256: context.classifierModelSHA256,
                runtimeVersion: context.runtimeVersion
              )
        else {
            return
        }

        // Diagnostics must not interrupt recognition or catch persistence.
        try? await recorder.append(record)
    }

    static func persistTestInputTensor(
        context: RecognitionTimingContext,
        tensorName: String,
        modelID: String,
        shape: [Int],
        tensorData: Data
    ) {
#if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--recognition-test-export-evidence"),
              tensorName.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
              })
        else { return }

        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let attemptDirectory = documentsDirectory
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("ValidationTensors", isDirectory: true)
            .appendingPathComponent(context.attemptID.uuidString.lowercased(), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: attemptDirectory, withIntermediateDirectories: true)
            let filename = "\(tensorName).f32le"
            try tensorData.write(to: attemptDirectory.appendingPathComponent(filename), options: .atomic)
            let digest = SHA256.hash(data: tensorData).map { String(format: "%02x", $0) }.joined()
            let tensorMetadata: [String: Any] = [
                "tensor_name": tensorName,
                "filename": filename,
                "model_id": modelID,
                "shape": shape,
                "dtype": "float32",
                "byte_order": "little",
                "sha256": digest,
                "byte_count": tensorData.count,
                "user_photo_included": false
            ]
            let manifestURL = attemptDirectory.appendingPathComponent("tensor-manifest.json")
            let previousManifest = try? Data(contentsOf: manifestURL)
            let previousValue = previousManifest.flatMap {
                try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
            }
            var tensors = previousValue?["tensors"] as? [[String: Any]] ?? []
            tensors.removeAll { $0["tensor_name"] as? String == tensorName }
            tensors.append(tensorMetadata)
            let report: [String: Any] = [
                "schema_version": 1,
                "attempt_id": context.attemptID.uuidString.lowercased(),
                "photo_sha256": context.photoSHA256,
                "source_sha": context.sourceSHA as Any? ?? NSNull(),
                "tensors": tensors
            ]
            let manifest = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
            try manifest.write(to: manifestURL, options: .atomic)
        } catch {
            // Test-only diagnostics cannot interrupt the production inference path.
        }
#endif
    }

    static func persistTestPixelImage(
        context: RecognitionTimingContext,
        imageName: String,
        width: Int,
        height: Int,
        bytes: Data,
        pixelFormat: String = "RGB8",
        attributes: [String: Any] = [:]
    ) {
#if DEBUG
        guard ProcessInfo.processInfo.arguments.contains("--recognition-test-export-evidence"),
              width > 0, height > 0,
              imageName.utf8.allSatisfy({
                  (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
              }),
              pixelFormat == "RGB8",
              bytes.count == width * height * 3
        else { return }

        let documentsDirectory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let imageDirectory = documentsDirectory
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("ValidationImages", isDirectory: true)
            .appendingPathComponent(context.attemptID.uuidString.lowercased(), isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: imageDirectory, withIntermediateDirectories: true)
            let filename = "\(imageName).rgb8"
            try bytes.write(to: imageDirectory.appendingPathComponent(filename), options: .atomic)
            let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            let imageMetadata: [String: Any] = [
                "image_name": imageName,
                "filename": filename,
                "width": width,
                "height": height,
                "pixel_format": pixelFormat,
                "row_stride_bytes": width * 3,
                "sha256": digest,
                "byte_count": bytes.count,
                "user_photo_included": false,
                "controlled_test_pixels_included": true,
                "attributes": attributes,
            ]
            let manifestURL = imageDirectory.appendingPathComponent("pixel-image-manifest.json")
            let previousManifest = try? Data(contentsOf: manifestURL)
            let previousValue = previousManifest.flatMap {
                try? JSONSerialization.jsonObject(with: $0) as? [String: Any]
            }
            var images = previousValue?["images"] as? [[String: Any]] ?? []
            images.removeAll { $0["image_name"] as? String == imageName }
            images.append(imageMetadata)
            let manifest: [String: Any] = [
                "schema_version": 1,
                "attempt_id": context.attemptID.uuidString.lowercased(),
                "photo_sha256": context.photoSHA256,
                "source_sha": context.sourceSHA as Any? ?? NSNull(),
                "images": images,
            ]
            let encodedManifest = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
            try encodedManifest.write(to: manifestURL, options: .atomic)
        } catch {
            // Test-only diagnostics cannot interrupt recognition or catch persistence.
        }
#endif
    }

    static func timingJSONLines(for context: RecognitionTimingContext) async throws -> Data {
        guard let recorder else { throw EvidenceDataError.timingUnavailable }
        return try await recorder.jsonLines(forAttemptID: context.attemptID)
    }

    static func recordMemory(context: RecognitionTimingContext, phase: String) async {
        guard let memoryRecorder else { return }
        let footprint = currentPhysicalFootprint()
        let sample = RecognitionMemorySample(
            sessionID: context.sessionID,
            attemptID: context.attemptID,
            imageID: context.imageID,
            photoSHA256: context.photoSHA256,
            sourceSHA: context.sourceSHA,
            phase: phase,
            capturedAt: .now,
            physicalFootprintBytes: footprint,
            measurementStatus: footprint == nil ? "UNAVAILABLE" : "MEASURED"
        )
        try? await memoryRecorder.append(sample)
    }

    static func memoryJSONLines(for context: RecognitionTimingContext) async -> Data {
        guard let memoryRecorder,
              let data = try? await memoryRecorder.jsonLines(forAttemptID: context.attemptID),
              !data.isEmpty
        else {
            return Data("{\"attempt_id\":\"\(context.attemptID.uuidString.lowercased())\",\"measurement_status\":\"NOT_MEASURED\"}\n".utf8)
        }
        return data
    }

    static func recordCatchReadback(
        context: RecognitionTimingContext,
        savedSpeciesKey: String,
        savedSpeciesName: String,
        predictedSpeciesKey: String?,
        predictedSpeciesName: String?,
        predictedConfidence: Double?,
        predictedClassIndex: Int?,
        capturedAt: Date,
        lengthCentimeters: Double?,
        weightKilograms: Double?,
        hasLocation: Bool,
        hasStory: Bool,
        storedPhotoSHA256: String?
    ) {
        guard let diagnosticsDirectoryURL else { return }
        let summary = RecognitionSavedCatchEvidence(
            attemptID: context.attemptID.uuidString.lowercased(),
            imageID: context.imageID,
            photoSHA256: context.photoSHA256,
            savedSpeciesKey: savedSpeciesKey,
            savedSpeciesName: savedSpeciesName,
            predictedSpeciesKey: predictedSpeciesKey,
            predictedSpeciesName: predictedSpeciesName,
            predictedConfidence: predictedConfidence,
            predictedClassIndex: predictedClassIndex,
            capturedAt: capturedAt,
            lengthCentimeters: lengthCentimeters,
            weightKilograms: weightKilograms,
            hasLocation: hasLocation,
            hasStory: hasStory,
            storedPhotoSHA256: storedPhotoSHA256
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(summary) else { return }
        let destination = diagnosticsDirectoryURL
            .appendingPathComponent("catch-readback", isDirectory: true)
            .appendingPathComponent("\(context.attemptID.uuidString.lowercased()).json")
        try? FileManager.default.createDirectory(
            at: destination.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: destination, options: .atomic)
    }

    static func catchReadbackJSON(for context: RecognitionTimingContext) -> Data? {
        guard let diagnosticsDirectoryURL else { return nil }
        let url = diagnosticsDirectoryURL
            .appendingPathComponent("catch-readback", isDirectory: true)
            .appendingPathComponent("\(context.attemptID.uuidString.lowercased()).json")
        return try? Data(contentsOf: url)
    }

    static func recordSkipped(
        context: RecognitionTimingContext,
        modelVersion: String,
        stage: RecognitionStage,
        reason: RecognitionFailureReason
    ) async {
        let now = RecognitionTimepoint.now
        await record(
            context: context,
            modelVersion: modelVersion,
            stage: stage,
            startedAt: now,
            endedAt: now,
            status: .skipped,
            failureReason: reason
        )
    }

    private static func currentPhysicalFootprint() -> UInt64? {
        var info = task_vm_info_data_t()
        let infoCount = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        var count = infoCount
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(infoCount)) { rebound in
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        return info.phys_footprint
    }
}

private struct RecognitionMemorySample: Codable, Sendable {
    let sessionID: UUID
    let attemptID: UUID
    let imageID: String
    let photoSHA256: String
    let sourceSHA: String?
    let phase: String
    let capturedAt: Date
    let physicalFootprintBytes: UInt64?
    let measurementStatus: String

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case attemptID = "attempt_id"
        case imageID = "image_id"
        case photoSHA256 = "photo_sha256"
        case sourceSHA = "source_sha"
        case phase
        case capturedAt = "captured_at"
        case physicalFootprintBytes = "physical_footprint_bytes"
        case measurementStatus = "measurement_status"
    }
}

private actor RecognitionMemoryRecorder {
    private let fileURL: URL

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    func append(_ sample: RecognitionMemorySample) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var line = try encoder.encode(sample)
        line.append(0x0A)
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
    }

    func jsonLines(forAttemptID attemptID: UUID) throws -> Data {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw EvidenceDataError.timingUnavailable
        }
        let contents = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var output = Data()
        for line in contents.split(separator: 0x0A) {
            let sample = try decoder.decode(RecognitionMemorySample.self, from: Data(line))
            guard sample.attemptID == attemptID else { continue }
            output.append(try encoder.encode(sample))
            output.append(0x0A)
        }
        return output
    }
}

private struct RecognitionSavedCatchEvidence: Codable {
    let attemptID: String
    let imageID: String
    let photoSHA256: String
    let savedSpeciesKey: String
    let savedSpeciesName: String
    let predictedSpeciesKey: String?
    let predictedSpeciesName: String?
    let predictedConfidence: Double?
    let predictedClassIndex: Int?
    let capturedAt: Date
    let lengthCentimeters: Double?
    let weightKilograms: Double?
    let hasLocation: Bool
    let hasStory: Bool
    let storedPhotoSHA256: String?

    enum CodingKeys: String, CodingKey {
        case attemptID = "attempt_id"
        case imageID = "image_id"
        case photoSHA256 = "photo_sha256"
        case savedSpeciesKey = "saved_species_key"
        case savedSpeciesName = "saved_species_name"
        case predictedSpeciesKey = "predicted_species_key"
        case predictedSpeciesName = "predicted_species_name"
        case predictedConfidence = "predicted_confidence"
        case predictedClassIndex = "predicted_class_index"
        case capturedAt = "captured_at"
        case lengthCentimeters = "length_centimeters"
        case weightKilograms = "weight_kilograms"
        case hasLocation = "has_location"
        case hasStory = "has_story"
        case storedPhotoSHA256 = "stored_photo_sha256"
    }
}

enum EvidenceDataError: Error {
    case timingUnavailable
    case visionKitIdentityMismatch
    case visionKitArtifactInvalid
}
