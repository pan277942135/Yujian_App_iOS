import Foundation
import YujianDomain

/// A conservative diagnostic screen for candidate masks. Passing it does not
/// establish fish anatomy quality, Ground Truth IoU, or production admission.
enum FishMaskQualityGate {
    static let minimumForegroundAreaRatio = 0.005
    static let maximumForegroundAreaRatio = 0.80
    static let minimumDetectorBoxCoverage = 0.25
    static let minimumForegroundWithinDetectorBoxShare = 0.50
    static let minimumDetectorBoxIoU = 0.10

    static func evaluate(_ measurements: FishMaskMeasurements) -> FishMaskQualityEvaluation {
        guard measurements.foregroundPixelCount > 0 else {
            return rejected("EMPTY_MASK")
        }
        guard let bounds = measurements.bounds, bounds.isValid else {
            return rejected("INVALID_MASK_BOUNDS")
        }
        guard measurements.foregroundAreaRatio.isFinite,
              (minimumForegroundAreaRatio...maximumForegroundAreaRatio).contains(measurements.foregroundAreaRatio)
        else {
            return rejected("FOREGROUND_AREA_OUT_OF_RANGE")
        }
        guard measurements.detectorBoxCoverage.isFinite,
              measurements.detectorBoxCoverage >= minimumDetectorBoxCoverage
        else {
            return rejected("DETECTOR_BOX_COVERAGE_TOO_LOW")
        }
        guard measurements.foregroundWithinDetectorBoxShare.isFinite,
              measurements.foregroundWithinDetectorBoxShare >= minimumForegroundWithinDetectorBoxShare
        else {
            return rejected("FOREGROUND_OUTSIDE_DETECTOR_BOX")
        }
        guard measurements.bboxIntersectionOverUnion.isFinite,
              measurements.bboxIntersectionOverUnion >= minimumDetectorBoxIoU
        else {
            return rejected("DETECTOR_BOX_IOU_TOO_LOW")
        }
        return FishMaskQualityEvaluation(status: .diagnosticChecksPassed, failureCode: nil)
    }

    private static func rejected(_ code: String) -> FishMaskQualityEvaluation {
        FishMaskQualityEvaluation(status: .rejected, failureCode: code)
    }
}
