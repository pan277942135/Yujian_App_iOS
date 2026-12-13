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

    enum AssetStatusQueryState: String, Sendable {
        case returned = "RETURNED"
        case timedOut = "TIMED_OUT"
        case cancelled = "CANCELLED"
    }

    struct AssetStatusSnapshot: Sendable {
        let status: AssetStatus
        let error: VisionErrorDetails?
        let queryState: AssetStatusQueryState
        let queryDurationMilliseconds: Double?
        let queryStarted: Bool

        var queryTimedOut: Bool { queryState == .timedOut }

        init(
            status: AssetStatus,
            error: VisionErrorDetails?,
            queryState: AssetStatusQueryState = .returned,
            queryDurationMilliseconds: Double? = nil,
            queryStarted: Bool = true
        ) {
            self.status = status
            self.error = error
            self.queryState = queryState
            self.queryDurationMilliseconds = queryDurationMilliseconds
            self.queryStarted = queryStarted
        }
    }

    static func assetStatus(seedBox: NormalizedRect) async -> AssetStatusSnapshot {
        let request = GenerateIterativeSegmentationRequest(seedBox: seedBox)
        return switch await request.assetStatus {
        case .ready:
            AssetStatusSnapshot(status: .ready, error: nil)
        case .notReady:
            AssetStatusSnapshot(status: .notReady, error: nil)
        case .downloading:
            AssetStatusSnapshot(status: .downloading, error: nil)
        case .error(let error):
            AssetStatusSnapshot(status: .error, error: VisionErrorDetails(error: error))
        @unknown default:
            AssetStatusSnapshot(status: .unknown, error: nil)
        }
    }

    static func assetStatusDescription(seedBox: NormalizedRect) async -> String {
        await assetStatus(seedBox: seedBox).status.rawValue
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
        try Task.checkCancellation()
        let observation = try await request.perform(on: image)
        try Task.checkCancellation()
        return VisionSeedBoxPOCResult(
            observation: observation,
            quality: quality,
            revision: revision
        )
    }
}

final class VisionErrorDetails: Sendable {
    let type: String
    let domain: String
    let code: Int
    let localizedDescription: String
    let userInfo: [String: String]
    let underlying: VisionErrorDetails?

    init(error: Error, depth: Int = 0) {
        let nsError = error as NSError
        type = String(describing: Swift.type(of: error))
        domain = Self.sanitize(nsError.domain, maxLength: 120)
        code = nsError.code
        localizedDescription = Self.sanitize(nsError.localizedDescription, maxLength: 240)
        var sanitizedUserInfo: [String: String] = [:]
        for key in [NSLocalizedFailureReasonErrorKey, NSLocalizedRecoverySuggestionErrorKey] {
            if let value = nsError.userInfo[key] as? String {
                sanitizedUserInfo[key] = Self.sanitize(value, maxLength: 200)
            }
        }
        userInfo = sanitizedUserInfo
        if depth < 2, let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error {
            self.underlying = VisionErrorDetails(error: underlying, depth: depth + 1)
        } else {
            underlying = nil
        }
    }

    var dictionary: [String: Any] {
        [
            "type": type,
            "domain": domain,
            "code": code,
            "localized_description": localizedDescription,
            "sanitized_user_info": userInfo,
            "underlying": underlying?.dictionary as Any? ?? NSNull(),
        ]
    }

    private static func sanitize(_ value: String, maxLength: Int) -> String {
        let singleLine = value.replacingOccurrences(of: "[\\r\\n\\t]+", with: " ", options: .regularExpression)
        let noURLs = singleLine.replacingOccurrences(
            of: "https?://[^\\s]+",
            with: "<url>",
            options: .regularExpression
        )
        let noPaths = noURLs.replacingOccurrences(
            of: "(?<![A-Za-z0-9])/(?:[^\\s/]+/)*[^\\s]*",
            with: "<path>",
            options: .regularExpression
        )
        return String(noPaths.prefix(maxLength))
    }
}
#endif
