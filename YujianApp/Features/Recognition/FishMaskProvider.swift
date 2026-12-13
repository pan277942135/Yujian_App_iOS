import Foundation
import YujianDomain

enum FishMaskCoordinateSpace: String, Codable, Sendable {
    case originalImageNormalizedTopLeft = "ORIGINAL_IMAGE_NORMALIZED_TOP_LEFT"
}

enum FishMaskAssociationStatus: String, Codable, Sendable {
    case matched = "MATCHED_BY_DETECTOR_BBOX"
    case ambiguous = "AMBIGUOUS"
    case noOverlap = "NO_DETECTOR_BBOX_OVERLAP"
    case notRun = "NOT_RUN"
}

struct FishMaskProviderCapabilities: Codable, Equatable, Sendable {
    let providerName: String
    let providerVersion: String
    let isAvailable: Bool
    let reasonCode: String?
}

struct FishMaskRequest: Sendable {
    let photo: RecognitionPhoto
    let attemptID: UUID
    let detectorBox: NormalizedFishBox
}

struct FishMaskResult: Sendable {
    let providerName: String
    let providerVersion: String
    let attemptID: UUID
    let photoSHA256: String
    let sourceImageWidth: Int?
    let sourceImageHeight: Int?
    let maskAlpha: Data?
    let maskWidth: Int?
    let maskHeight: Int?
    let coordinateSpace: FishMaskCoordinateSpace
    let orientation: String
    let maskPixelCount: Int?
    let maskBoundingBox: NormalizedFishBox?
    let detectorBBoxIoU: Double?
    let detectorBBoxCoverage: Double?
    let foregroundWithinDetectorBBoxShare: Double?
    let foregroundAreaRatio: Double?
    let durationMilliseconds: Double
    let requestStarted: Bool
    let associationStatus: FishMaskAssociationStatus
    let qualityGateStatus: FishMaskQualityGateStatus
    let qualityFailureCode: String?
    let artifactFileNames: [String]
    let failureCode: String?

    var canDisplayDiagnosticMask: Bool {
        maskAlpha != nil && qualityGateStatus == .diagnosticChecksPassed
    }
}

protocol FishMaskProvider: Sendable {
    var providerName: String { get }
    func prepareCapabilities() async -> FishMaskProviderCapabilities
    func extractMask(_ request: FishMaskRequest) async -> FishMaskResult
    func cancel(attemptID: UUID) async
}

struct FishMaskMeasurements: Sendable {
    let foregroundPixelCount: Int
    let foregroundAreaRatio: Double
    let bboxIntersectionOverUnion: Double
    let detectorBoxCoverage: Double
    let foregroundWithinDetectorBoxShare: Double
    let bounds: NormalizedFishBox?
}

struct FishMaskPixelRect: Equatable, Sendable {
    let left: Int
    let top: Int
    let right: Int
    let bottom: Int

    var width: Int { right - left }
    var height: Int { bottom - top }
    var area: Int { width * height }
}

enum FishMaskCoordinateMapper {
    static func uprightPixelSize(encodedWidth: Int, encodedHeight: Int, exifOrientation: Int) -> (width: Int, height: Int)? {
        guard encodedWidth > 0, encodedHeight > 0, (1...8).contains(exifOrientation) else { return nil }
        return switch exifOrientation {
        case 5, 6, 7, 8: (encodedHeight, encodedWidth)
        default: (encodedWidth, encodedHeight)
        }
    }

    static func pixelRect(for box: NormalizedFishBox, width: Int, height: Int) -> FishMaskPixelRect? {
        guard width > 0, height > 0, box.isValid else { return nil }
        let normalized = box.normalized
        let left = max(0, Int(floor(Double(normalized.x1) * Double(width))))
        let top = max(0, Int(floor(Double(normalized.y1) * Double(height))))
        let right = min(width, Int(ceil(Double(normalized.x2) * Double(width))))
        let bottom = min(height, Int(ceil(Double(normalized.y2) * Double(height))))
        guard right > left, bottom > top else { return nil }
        return FishMaskPixelRect(left: left, top: top, right: right, bottom: bottom)
    }
}

enum FishMaskQualityGateStatus: String, Codable, Equatable, Sendable {
    case diagnosticChecksPassed = "DIAGNOSTIC_CHECKS_PASSED"
    case rejected = "QUALITY_GATE_REJECTED"
}

struct FishMaskQualityEvaluation: Sendable {
    let status: FishMaskQualityGateStatus
    let failureCode: String?
}
