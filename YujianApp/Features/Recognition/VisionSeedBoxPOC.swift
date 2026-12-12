#if compiler(>=6.2)
import CoreGraphics
import CoreVideo
import Vision

@available(iOS 27.0, *)
enum VisionSeedBoxQuality: String, CaseIterable, Sendable {
    case fast
    case balanced
    case accurate

    var requestValue: GenerateIterativeSegmentationRequest.QualityLevel {
        switch self {
        case .fast: .fast
        case .balanced: .balanced
        case .accurate: .accurate
        }
    }
}

@available(iOS 27.0, *)
struct VisionSeedBoxPOCResult {
    let observation: PixelBufferObservation?
    let quality: VisionSeedBoxQuality
    let revision: GenerateIterativeSegmentationRequest.Revision

    var maskPixelBuffer: CVPixelBuffer? { observation?.pixelBuffer }
}

/// Isolated iOS 27 SDK proof for Vision SeedBox. It accepts the real detector
/// rectangle in top-left normalized coordinates and performs the Vision request
/// in the lower-left coordinate system used by Vision observations.
@available(iOS 27.0, *)
enum VisionSeedBoxPOC {
    static func assetStatusDescription() async -> String {
        let box = NormalizedRect(x: 0, y: 0, width: 1, height: 1)
        let request = GenerateIterativeSegmentationRequest(seedBox: box)
        return String(describing: await request.assetStatus)
    }

    static func segment(
        image: CGImage,
        detectorBoxTopLeft: CGRect,
        quality: VisionSeedBoxQuality
    ) async throws -> VisionSeedBoxPOCResult? {
        guard detectorBoxTopLeft.minX >= 0,
              detectorBoxTopLeft.minY >= 0,
              detectorBoxTopLeft.maxX <= 1,
              detectorBoxTopLeft.maxY <= 1,
              detectorBoxTopLeft.width > 0,
              detectorBoxTopLeft.height > 0
        else {
            return nil
        }

        let visionBox = NormalizedRect(
            x: detectorBoxTopLeft.minX,
            y: 1 - detectorBoxTopLeft.maxY,
            width: detectorBoxTopLeft.width,
            height: detectorBoxTopLeft.height
        )
        let request = GenerateIterativeSegmentationRequest(seedBox: visionBox)
        request.qualityLevel = quality.requestValue
        let revision = request.revision
        let observation = try await request.perform(on: image)
        return VisionSeedBoxPOCResult(
            observation: observation,
            quality: quality,
            revision: revision
        )
    }
}
#endif
