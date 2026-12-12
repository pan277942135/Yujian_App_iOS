#if compiler(>=6.2)
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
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

    var maskPixelBuffer: CVReadOnlyPixelBuffer? { observation?.pixelBuffer }
}

/// Isolated iOS 27 SDK proof for Vision SeedBox. It accepts the real detector
/// rectangle in top-left normalized coordinates and performs the Vision request
/// in the lower-left coordinate system used by Vision observations.
@available(iOS 27.0, *)
enum VisionSeedBoxPOC {
    enum AssetStatus: String, Sendable {
        case ready
        case notReady
        case downloading
        case error
        case unknown
    }

    static func assetStatus(seedBox: NormalizedRect) async -> AssetStatus {
        let request = GenerateIterativeSegmentationRequest(seedBox: seedBox)
        return switch await request.assetStatus {
        case .ready:
            .ready
        case .notReady:
            .notReady
        case .downloading:
            .downloading
        case .error(_):
            .error
        @unknown default:
            .unknown
        }
    }

    static func assetStatusDescription(seedBox: NormalizedRect) async -> String {
        await assetStatus(seedBox: seedBox).rawValue
    }

    static func apiRevisionDescription(seedBox: NormalizedRect) -> String {
        String(describing: GenerateIterativeSegmentationRequest(seedBox: seedBox).revision)
    }

    static func downloadAssets(seedBox: NormalizedRect) async throws {
        let request = GenerateIterativeSegmentationRequest(seedBox: seedBox)
        try await request.downloadAssets()
    }

    static func visionSeedBox(fromTopLeft box: CGRect) -> NormalizedRect {
        NormalizedRect(
            x: box.minX,
            y: 1 - box.maxY,
            width: box.width,
            height: box.height
        )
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

        let visionBox = visionSeedBox(fromTopLeft: detectorBoxTopLeft)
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
