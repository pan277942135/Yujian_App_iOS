import Foundation

public struct RecognitionPhoto: Sendable, Equatable {
    public let bytes: Data
    public let imageSHA256: String

    public init(bytes: Data, imageSHA256: String) {
        self.bytes = bytes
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
    case imageDecode = "IMAGE_DECODE"
    case exifNormalize = "EXIF_NORMALIZE"
    case detectorPreprocess = "DETECTOR_PREPROCESS"
    case detectorInference = "DETECTOR_INFERENCE"
    case bboxSelection = "BBOX_SELECTION"
    case classifierPreprocess = "CLASSIFIER_PREPROCESS"
    case classifierInference = "CLASSIFIER_INFERENCE"
    case visionSegmentation = "VISION_SEGMENTATION"
    case maskRestore = "MASK_RESTORE"
    case maskQualityGate = "MASK_QUALITY_GATE"
    case fishPathBuild = "FISHPATH_BUILD"
    case fishPathRender = "FISHPATH_RENDER"
    case resultFirstFrame = "RESULT_FIRST_FRAME"
    case resultFormReady = "RESULT_FORM_READY"
    case catchSave = "CATCH_SAVE"
    case catchReadback = "CATCH_READBACK"
}

public struct RecognitionTimingRecord: Codable, Equatable, Sendable {
    public let sessionID: UUID
    public let attemptID: UUID
    public let imageID: String
    public let photoSHA256: String
    public let modelVersion: String
    public let stage: RecognitionStage
    public let startTime: Date
    public let endTime: Date
    public let status: String
    public let failureReason: String?

    public var durationMilliseconds: Double {
        max(0, endTime.timeIntervalSince(startTime) * 1_000)
    }

    enum CodingKeys: String, CodingKey {
        case sessionID = "session_id"
        case attemptID = "attempt_id"
        case imageID = "image_id"
        case photoSHA256 = "photo_sha256"
        case modelVersion = "model_version"
        case stage
        case startTime = "start_time"
        case endTime = "end_time"
        case status
        case failureReason = "failure_reason"
    }
}
