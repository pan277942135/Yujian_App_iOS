import Foundation

public struct RecognitionPhoto: Sendable, Equatable {
    public let bytes: Data
    public let imageID: String
    public let imageSHA256: String

    public init(bytes: Data, imageID: String = UUID().uuidString, imageSHA256: String) {
        self.bytes = bytes
        self.imageID = imageID
        self.imageSHA256 = imageSHA256
    }
}

public struct RecognitionAttempt: Sendable, Equatable, Identifiable {
    public let sessionID: UUID
    public let attemptID: UUID
    public let photo: RecognitionPhoto

    public var id: UUID { attemptID }

    public init(sessionID: UUID, attemptID: UUID = UUID(), photo: RecognitionPhoto) {
        self.sessionID = sessionID
        self.attemptID = attemptID
        self.photo = photo
    }
}

public struct SpeciesPrediction: Sendable, Equatable {
    public let classIndex: Int
    public let speciesKey: String
    public let confidence: Float

    public init(classIndex: Int, speciesKey: String, confidence: Float) {
        self.classIndex = classIndex
        self.speciesKey = speciesKey
        self.confidence = confidence
    }
}

public struct SegmentationResult: Sendable, Equatable {
    public let width: Int
    public let height: Int
    public let alphaMask: Data
    public let sourceImageSHA256: String
    public let attemptID: UUID
}

public protocol FishDetectorProtocol: Sendable {
    func detect(photo: RecognitionPhoto) async throws -> [FishDetection]
}

public protocol FishClassifierProtocol: Sendable {
    func classify(photo: RecognitionPhoto, crop: NormalizedFishBox) async throws -> [SpeciesPrediction]
}

public protocol FishSegmenterProtocol: Sendable {
    func segment(photo: RecognitionPhoto, seedBox: NormalizedFishBox, attemptID: UUID) async throws -> SegmentationResult
}

public enum RecognitionStage: String, Codable, Sendable {
    case imagePicker = "IMAGE_PICKER"
    case photoReady = "PHOTO_READY"
    case imageDecode = "IMAGE_DECODE"
    case exifNormalize = "EXIF_NORMALIZE"
    case detectorPreprocess = "DETECTOR_PREPROCESS"
    case detectorInference = "DETECTOR_INFERENCE"
    case detectorOrientationRetry = "DETECTOR_ORIENTATION_RETRY"
    case detectorOutputReady = "DETECTOR_OUTPUT_READY"
    case bboxSelection = "BBOX_SELECTION"
    case classifierCropReady = "CLASSIFIER_CROP_READY"
    case classifierPreprocess = "CLASSIFIER_PREPROCESS"
    case classifierInference = "CLASSIFIER_INFERENCE"
    case classifierOutputReady = "CLASSIFIER_OUTPUT_READY"
    case visionAssetStatus = "VISION_ASSET_STATUS"
    case visionAssetDownload = "VISION_ASSET_DOWNLOAD"
    case visionSegmentation = "VISION_SEGMENTATION"
    case visionQualityLevel = "VISION_QUALITY_LEVEL"
    case maskOutputReady = "MASK_OUTPUT_READY"
    case maskRestore = "MASK_RESTORE"
    case maskQualityGate = "MASK_QUALITY_GATE"
    case fishPathBuild = "FISHPATH_BUILD"
    case fishPathRender = "FISHPATH_RENDER"
    case resultFirstFrame = "RESULT_FIRST_FRAME"
    case resultFramePresented = "RESULT_FRAME_PRESENTED"
    case resultDataReady = "RESULT_DATA_READY"
    case resultViewAppear = "RESULT_VIEW_APPEAR"
    case resultFormReady = "RESULT_FORM_READY"
    case resultFormInteractive = "RESULT_FORM_INTERACTIVE"
    case memorySample = "MEMORY_SAMPLE"
    case attemptCancelled = "ATTEMPT_CANCELLED"
    case attemptFailed = "ATTEMPT_FAILED"
    case recognitionAttemptStart = "RECOGNITION_ATTEMPT_START"
    case resultSpeciesCorrected = "RESULT_SPECIES_CORRECTED"
    case attemptComplete = "ATTEMPT_COMPLETE"
    case catchSave = "CATCH_SAVE"
    case catchReadback = "CATCH_READBACK"
}

public enum RecognitionTimingStatus: String, Codable, Sendable {
    case success = "SUCCESS"
    case failure = "FAILURE"
    case cancelled = "CANCELLED"
    case skipped = "SKIPPED"
}

/// Stable, privacy-safe reason codes. Never store localized errors, paths, or photo data here.
public enum RecognitionFailureReason: String, Codable, Sendable {
    case invalidInput = "INVALID_INPUT"
    case runtimeUnavailable = "RUNTIME_UNAVAILABLE"
    case inferenceFailed = "INFERENCE_FAILED"
    case qualityGateRejected = "QUALITY_GATE_REJECTED"
    case userCancelled = "USER_CANCELLED"
    case storageFailed = "STORAGE_FAILED"
    case readbackMismatch = "READBACK_MISMATCH"
    case combinedIntoImageDecode = "COMBINED_INTO_IMAGE_DECODE"
    case featureNotImplemented = "FEATURE_NOT_IMPLEMENTED"
    case assetsAlreadyReady = "ASSETS_ALREADY_READY"
    case assetDownloadFailed = "ASSET_DOWNLOAD_FAILED"
}

public struct RecognitionTimingRecord: Codable, Equatable, Sendable {
    public let sessionID: UUID
    public let attemptID: UUID
    public let imageID: String
    public let photoSHA256: String
    public let modelVersion: String
    public let sourceSHA: String?
    public let detectorModelVersion: String?
    public let detectorModelSHA256: String?
    public let classifierModelVersion: String?
    public let classifierModelSHA256: String?
    public let runtimeVersion: String?
    public let stage: RecognitionStage
    public let startTime: Date
    public let endTime: Date
    public let durationMilliseconds: Double
    public let status: RecognitionTimingStatus
    public let failureReason: RecognitionFailureReason?

    public init(
        sessionID: UUID,
        attemptID: UUID,
        imageID: String,
        photoSHA256: String,
        modelVersion: String,
        stage: RecognitionStage,
        startTime: Date,
        endTime: Date,
        status: RecognitionTimingStatus,
        failureReason: RecognitionFailureReason? = nil,
        durationMilliseconds: Double? = nil,
        sourceSHA: String? = nil,
        detectorModelVersion: String? = nil,
        detectorModelSHA256: String? = nil,
        classifierModelVersion: String? = nil,
        classifierModelSHA256: String? = nil,
        runtimeVersion: String? = nil
    ) throws {
        guard !imageID.isEmpty, !modelVersion.isEmpty else {
            throw ValidationError.missingIdentity
        }
        guard photoSHA256.count == 64,
              photoSHA256.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
        else {
            throw ValidationError.invalidPhotoHash
        }
        guard startTime.timeIntervalSince1970.isFinite,
              endTime.timeIntervalSince1970.isFinite
        else {
            throw ValidationError.invalidTimeRange
        }
        let duration: Double
        if let durationMilliseconds {
            guard durationMilliseconds.isFinite, durationMilliseconds >= 0 else {
                throw ValidationError.invalidTimeRange
            }
            duration = durationMilliseconds
        } else {
            guard endTime >= startTime else {
                throw ValidationError.invalidTimeRange
            }
            duration = endTime.timeIntervalSince(startTime) * 1_000
        }
        guard (status == .success) == (failureReason == nil) else {
            throw ValidationError.statusReasonMismatch
        }

        self.sessionID = sessionID
        self.attemptID = attemptID
        self.imageID = imageID
        self.photoSHA256 = photoSHA256
        self.modelVersion = modelVersion
        self.sourceSHA = sourceSHA
        self.detectorModelVersion = detectorModelVersion
        self.detectorModelSHA256 = detectorModelSHA256
        self.classifierModelVersion = classifierModelVersion
        self.classifierModelSHA256 = classifierModelSHA256
        self.runtimeVersion = runtimeVersion
        self.stage = stage
        self.startTime = startTime
        self.endTime = endTime
        self.durationMilliseconds = duration
        self.status = status
        self.failureReason = failureReason
    }

    public enum ValidationError: Error, Equatable {
        case missingIdentity
        case invalidPhotoHash
        case invalidTimeRange
        case statusReasonMismatch
    }

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case attemptID = "attempt_id"
        case imageID = "image_id"
        case photoSHA256 = "photo_sha256"
        case modelVersion = "model_version"
        case sourceSHA = "source_sha"
        case detectorModelVersion = "detector_model_version"
        case detectorModelSHA256 = "detector_model_sha256"
        case classifierModelVersion = "classifier_model_version"
        case classifierModelSHA256 = "classifier_model_sha256"
        case runtimeVersion = "runtime_version"
        case stage
        case startTime = "start_time"
        case endTime = "end_time"
        case durationMilliseconds = "duration_ms"
        case status
        case failureReason = "failure_reason"
    }
}

/// Appends one validated, photo-free timing event per line. Actor isolation keeps concurrent
/// classifier and segmentation events from interleaving in the diagnostic file.
public actor RecognitionTimingRecorder {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func append(_ record: RecognitionTimingRecord) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        var line = try encoder.encode(record)
        line.append(0x0A)

        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: directory,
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

    public func jsonLines(forAttemptID attemptID: UUID) throws -> Data {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            throw ExportError.noRecords
        }
        let contents = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .millisecondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]

        var output = Data()
        for line in contents.split(separator: 0x0A) {
            let record = try decoder.decode(RecognitionTimingRecord.self, from: Data(line))
            guard record.attemptID == attemptID else { continue }
            output.append(try encoder.encode(record))
            output.append(0x0A)
        }
        guard !output.isEmpty else { throw ExportError.noRecords }
        return output
    }

    public enum ExportError: Error, Equatable {
        case noRecords
    }
}
