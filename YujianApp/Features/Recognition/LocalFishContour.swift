import CryptoKit
import Foundation
import ImageIO
import Vision
import CoreVideo
import YujianDomain
import os

struct FishContourCandidate: Sendable {
    let alpha: Data
    let width, height: Int
    let plan: String
    static let source = "Vision.ForegroundInstance.r1/connected.v1"
}

protocol FishContourProviding: Sendable {
    func segment(_ attempt: RecognitionAttempt, assessment: FishDetectionAssessment,
                 orientation: String) async throws -> FishContourCandidate
}

/// The serial worker bounds simultaneous Vision requests even when an old
/// system inference cannot be interrupted. Only full-frame alpha is returned.
actor LocalFishContour: FishContourProviding {
    static let shared = LocalFishContour()
    enum Failure: String, Error { case ineligible, identity, decode, ambiguous, format }

    func segment(_ attempt: RecognitionAttempt, assessment: FishDetectionAssessment,
                 orientation: String) throws -> FishContourCandidate {
        try Task.checkCancellation()
        guard assessment.status == .ready, assessment.strongDetections.count == 1,
              let box = assessment.primary?.box, box.isValid else { throw Failure.ineligible }
        let photo = attempt.photo
        guard SHA256.hash(data: photo.bytes).map({ String(format: "%02x", $0) }).joined() == photo.imageSHA256
        else { throw Failure.identity }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 780,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(photo.bytes as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let rawW = props[kCGImagePropertyPixelWidth] as? Int,
              let rawH = props[kCGImagePropertyPixelHeight] as? Int,
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw Failure.decode }
        let exif = props[kCGImagePropertyOrientation] as? Int ?? 1
        let w = image.width, h = image.height
        guard (1...8).contains(exif), (13...780).contains(w), (13...780).contains(h),
              let rect = box.pixelCrop(width: w, height: h) else { throw Failure.decode }
        let request = VNGenerateForegroundInstanceMaskRequest()
        request.revision = VNGenerateForegroundInstanceMaskRequestRevision1
        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        try Task.checkCancellation()
        try handler.perform([request])
        try Task.checkCancellation()
        guard let observation = request.results?.first, observation.allInstances.count == 1
        else { throw Failure.ambiguous }
        let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
        guard CVPixelBufferGetWidth(buffer) == w, CVPixelBufferGetHeight(buffer) == h,
              CVPixelBufferLockBaseAddress(buffer, .readOnly) == kCVReturnSuccess else { throw Failure.format }
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { throw Failure.format }
        let format = CVPixelBufferGetPixelFormatType(buffer)
        var alpha = [UInt8]()
        alpha.reserveCapacity(w*h)
        for row in 0..<h {
            try Task.checkCancellation()
            let p = base.advanced(by: row * CVPixelBufferGetBytesPerRow(buffer))
            switch format {
            case kCVPixelFormatType_OneComponent8:
                alpha.append(contentsOf: UnsafeBufferPointer(start: p.assumingMemoryBound(to: UInt8.self), count: w))
            case kCVPixelFormatType_OneComponent32Float:
                for v in UnsafeBufferPointer(start: p.assumingMemoryBound(to: Float.self), count: w) {
                    guard v.isFinite else { throw Failure.format }
                    alpha.append(UInt8((255 * min(1, max(0, v))).rounded()))
                }
            default: throw Failure.format
            }
        }
        try ContourQuality.validate(alpha, width: w, height: h, x: rect.left..<rect.right, y: rect.top..<rect.bottom)
        try Task.checkCancellation()
        let plan = "raw=\(rawW)x\(rawH);exif=\(exif);topLeft=\(w)x\(h);det=\(orientation);box=\(box.x1),\(box.y1),\(box.x2),\(box.y2)"
        return FishContourCandidate(alpha: Data(alpha), width: w, height: h, plan: plan)
    }
}

/// Owned by the accepted attempt until its verified save hands it to CatchWriter.
final class ContourIntent: Sendable {
    let generation = UUID().uuidString
    let session, attempt, photo, sha: String
    let work: Task<FishContourCandidate?, Never>

    init(_ input: RecognitionAttempt, assessment: FishDetectionAssessment, orientation: String,
         provider: any FishContourProviding = LocalFishContour.shared) {
        session = input.sessionID.uuidString
        attempt = input.attemptID.uuidString.lowercased()
        photo = input.photo.imageID
        sha = input.photo.imageSHA256
        work = Task(priority: .utility) {
            do {
                let value = try await provider.segment(input, assessment: assessment, orientation: orientation)
                try Task.checkCancellation()
                os_signpost(.event, log: CatchMetrics.log, name: "ContourCandidate")
                return value
            } catch {
                let reason: String
                switch error {
                case let e as LocalFishContour.Failure: reason = e.rawValue
                case let e as ContourQuality.Rejection: reason = e.rawValue
                case is CancellationError: reason = "cancelled"
                default: reason = "visionUnavailable"
                }
                os_signpost(.event, log: CatchMetrics.log, name: "ContourRejected", "%{public}@", reason)
                return nil
            }
        }
    }
    var binding: String {
        [FishContourCandidate.source, session, photo, attempt, generation, sha].joined(separator: "|")
    }

    @MainActor private var transferred = false
    @MainActor func revoke() { if !transferred { work.cancel() } }
    @MainActor func transfer() -> Bool {
        guard !transferred, !work.isCancelled else { return false }
        transferred = true
        return true
    }
    deinit { work.cancel() }
}
