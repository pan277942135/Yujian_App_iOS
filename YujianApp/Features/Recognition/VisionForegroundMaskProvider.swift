import CoreGraphics
import CoreImage
import CoreVideo
import CryptoKit
import Foundation
import ImageIO
import Vision
import YujianDomain

/// Standalone Vision Foreground Instance route. It is available on iOS 17 and
/// does not depend on SeedBox assets or the iOS 27 SeedBox runner.
@available(iOS 17.0, *)
actor VisionForegroundMaskProvider: FishMaskProvider {
    nonisolated static let version = "VNGenerateForegroundInstanceMaskRequest/revision-1"
    nonisolated static let requestLimitMilliseconds = 30_000
    nonisolated static let maximumSourcePixels = 24_000_000

    nonisolated let providerName = "Vision Foreground Instance"
    private var activeRequests: [UUID: Task<FishMaskResult, Never>] = [:]
    private nonisolated static let requestGate = ForegroundInstanceRequestGate()

    func prepareCapabilities() async -> FishMaskProviderCapabilities {
        FishMaskProviderCapabilities(
            providerName: providerName,
            providerVersion: Self.version,
            isAvailable: true,
            reasonCode: nil
        )
    }

    func extractMask(_ request: FishMaskRequest) async -> FishMaskResult {
        guard activeRequests[request.attemptID] == nil else {
            return Self.failure(request, code: "ATTEMPT_ALREADY_RUNNING", startedAt: ProcessInfo.processInfo.systemUptime)
        }
        let work = Task.detached(priority: .userInitiated) {
            await Self.perform(request)
        }
        activeRequests[request.attemptID] = work
        let result = await work.value
        activeRequests.removeValue(forKey: request.attemptID)
        return result
    }

    func cancel(attemptID: UUID) async {
        activeRequests[attemptID]?.cancel()
    }

    private nonisolated static func perform(_ request: FishMaskRequest) async -> FishMaskResult {
        let gate = requestGate
        guard await gate.begin() else {
            return failure(request, code: "PRIOR_FOREGROUND_REQUEST_UNRESOLVED", startedAt: ProcessInfo.processInfo.systemUptime)
        }

        let startedAt = ProcessInfo.processInfo.systemUptime
        let (stream, continuation) = AsyncStream<ForegroundInstanceOutcome>.makeStream(
            bufferingPolicy: .bufferingOldest(1)
        )
        let work = Task.detached(priority: .userInitiated) {
            runVision(request, startedAt: startedAt)
        }
        _ = Task.detached(priority: .utility) {
            let result = await work.value
            await gate.finish()
            _ = continuation.yield(.completed(result))
        }
        let timeout = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(nanoseconds: UInt64(requestLimitMilliseconds) * 1_000_000)
            } catch {
                return
            }
            _ = continuation.yield(.timedOut)
        }
        let waiter = Task {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next() ?? .cancelled
        }
        let outcome = await withTaskCancellationHandler {
            await waiter.value
        } onCancel: {
            _ = continuation.yield(.cancelled)
            work.cancel()
            timeout.cancel()
            waiter.cancel()
        }
        timeout.cancel()
        waiter.cancel()
        continuation.finish()

        switch outcome {
        case .completed(let result):
            return result
        case .cancelled:
            return failure(request, code: "CANCELLED", startedAt: startedAt)
        case .timedOut:
            work.cancel()
            return failure(request, code: "REQUEST_TIMEOUT", startedAt: startedAt, requestStarted: true)
        }
    }

    private nonisolated static func runVision(
        _ request: FishMaskRequest,
        startedAt: TimeInterval
    ) -> FishMaskResult {
        guard sha256(request.photo.bytes) == request.photo.imageSHA256 else {
            return failure(request, code: "PHOTO_SHA256_MISMATCH", startedAt: startedAt)
        }
        guard request.detectorBox.isValid else {
            return failure(request, code: "INVALID_DETECTOR_BOX", startedAt: startedAt)
        }
        guard !Task.isCancelled else {
            return failure(request, code: "CANCELLED", startedAt: startedAt)
        }
        guard let image = uprightOriginalImage(from: request.photo.bytes) else {
            return failure(request, code: "ORIGINAL_IMAGE_DECODE_FAILED_OR_TOO_LARGE", startedAt: startedAt)
        }

        let handler = VNImageRequestHandler(cgImage: image, orientation: .up, options: [:])
        let visionRequest = VNGenerateForegroundInstanceMaskRequest()
        visionRequest.revision = VNGenerateForegroundInstanceMaskRequestRevision1
        visionRequest.preferBackgroundProcessing = false
        do {
            try Task.checkCancellation()
            try handler.perform([visionRequest])
            try Task.checkCancellation()
        } catch {
            return failure(request, code: Task.isCancelled ? "CANCELLED" : errorCode(error), startedAt: startedAt, requestStarted: true)
        }
        guard let observation = visionRequest.results?.first else {
            return failure(request, code: "NO_INSTANCE_MASK_OBSERVATION", startedAt: startedAt, requestStarted: true)
        }
        let instances = observation.allInstances
        guard !instances.isEmpty else {
            return failure(request, code: "NO_FOREGROUND_INSTANCES", startedAt: startedAt, requestStarted: true)
        }
        guard !Task.isCancelled else {
            return failure(request, code: "CANCELLED", startedAt: startedAt, requestStarted: true)
        }

        let imageContext = CIContext()
        var best: ForegroundMaskCandidate?
        var secondBestIoU = 0.0
        do {
            for index in instances {
                try Task.checkCancellation()
                let buffer = try observation.generateScaledMaskForImage(
                    forInstances: IndexSet(integer: index),
                    from: handler
                )
                guard let restored = restoredMaskImage(from: buffer, width: image.width, height: image.height),
                      let maskCGImage = imageContext.createCGImage(restored, from: restored.extent),
                      let alpha = grayBytes(maskCGImage),
                      let measurements = measure(alpha: alpha, width: image.width, height: image.height, box: request.detectorBox)
                else { continue }

                let candidate = ForegroundMaskCandidate(
                    index: index,
                    buffer: buffer,
                    alpha: alpha,
                    measurements: measurements
                )
                if let current = best {
                    if measurements.bboxIntersectionOverUnion > current.measurements.bboxIntersectionOverUnion {
                        secondBestIoU = max(secondBestIoU, current.measurements.bboxIntersectionOverUnion)
                        best = candidate
                    } else {
                        secondBestIoU = max(secondBestIoU, measurements.bboxIntersectionOverUnion)
                    }
                } else {
                    best = candidate
                }
            }
        } catch {
            return failure(request, code: Task.isCancelled ? "CANCELLED" : "INSTANCE_MASK_GENERATION_FAILED", startedAt: startedAt, requestStarted: true)
        }
        guard let best else {
            return failure(request, code: "NO_NONZERO_MASK_PIXELS", startedAt: startedAt, requestStarted: true)
        }
        guard best.measurements.foregroundPixelCount > 0,
              best.measurements.bboxIntersectionOverUnion > 0
        else {
            return failure(request, code: "NO_DETECTOR_BBOX_OVERLAP", startedAt: startedAt, requestStarted: true)
        }

        let associationIsAmbiguous = secondBestIoU > 0
            && best.measurements.bboxIntersectionOverUnion - secondBestIoU < max(0.05, best.measurements.bboxIntersectionOverUnion * 0.15)
        let quality = FishMaskQualityGate.evaluate(best.measurements)
        let association: FishMaskAssociationStatus = associationIsAmbiguous ? .ambiguous : .matched
        let maskIsDisplayable = !associationIsAmbiguous && quality.status == .diagnosticChecksPassed
        let artifactNames: [String]
        do {
            artifactNames = try writeArtifacts(
                candidate: best,
                originalImage: image,
                directory: evidenceDirectory(for: request.attemptID)
            )
        } catch {
            return failure(request, code: "MASK_ARTIFACT_WRITE_FAILED", startedAt: startedAt, requestStarted: true)
        }
        guard !Task.isCancelled else {
            removeArtifacts(artifactNames, attemptID: request.attemptID)
            return failure(request, code: "CANCELLED", startedAt: startedAt, requestStarted: true)
        }

        return FishMaskResult(
            providerName: "Vision Foreground Instance",
            providerVersion: version,
            attemptID: request.attemptID,
            photoSHA256: request.photo.imageSHA256,
            sourceImageWidth: image.width,
            sourceImageHeight: image.height,
            maskAlpha: maskIsDisplayable ? best.alpha : nil,
            maskWidth: image.width,
            maskHeight: image.height,
            coordinateSpace: .originalImageNormalizedTopLeft,
            orientation: "EXIF_NORMALIZED_UPRIGHT",
            maskPixelCount: best.measurements.foregroundPixelCount,
            maskBoundingBox: best.measurements.bounds,
            detectorBBoxIoU: best.measurements.bboxIntersectionOverUnion,
            detectorBBoxCoverage: best.measurements.detectorBoxCoverage,
            foregroundWithinDetectorBBoxShare: best.measurements.foregroundWithinDetectorBoxShare,
            foregroundAreaRatio: best.measurements.foregroundAreaRatio,
            durationMilliseconds: elapsedMilliseconds(since: startedAt),
            requestStarted: true,
            associationStatus: association,
            qualityGateStatus: quality.status,
            qualityFailureCode: associationIsAmbiguous ? "AMBIGUOUS_INSTANCE_ASSOCIATION" : quality.failureCode,
            artifactFileNames: artifactNames,
            failureCode: nil
        )
    }

    private nonisolated static func uprightOriginalImage(from data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
              width > 0, height > 0
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        guard let expectedSize = FishMaskCoordinateMapper.uprightPixelSize(
            encodedWidth: width,
            encodedHeight: height,
            exifOrientation: orientation
        ) else { return nil }
        let pixelCount = width.multipliedReportingOverflow(by: height)
        guard !pixelCount.overflow, pixelCount.partialValue <= maximumSourcePixels else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width == expectedSize.width,
              image.height == expectedSize.height
        else { return nil }
        return image
    }

    private nonisolated static func restoredMaskImage(from buffer: CVPixelBuffer, width: Int, height: Int) -> CIImage? {
        let source = CIImage(cvPixelBuffer: buffer)
        guard source.extent.width > 0, source.extent.height > 0 else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        return source
            .transformed(by: CGAffineTransform(translationX: -source.extent.minX, y: -source.extent.minY))
            .transformed(by: CGAffineTransform(
                scaleX: CGFloat(width) / source.extent.width,
                y: CGFloat(height) / source.extent.height
            ))
            .cropped(to: bounds)
    }

    private nonisolated static func grayBytes(_ image: CGImage) -> Data? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let rendered = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let address = buffer.baseAddress,
                  let context = CGContext(
                    data: address,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                  )
            else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .none
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return rendered ? Data(bytes) : nil
    }

    private nonisolated static func measure(
        alpha: Data,
        width: Int,
        height: Int,
        box: NormalizedFishBox
    ) -> FishMaskMeasurements? {
        guard width > 0, height > 0, alpha.count == width * height else { return nil }
        guard let boxRect = FishMaskCoordinateMapper.pixelRect(for: box, width: width, height: height) else { return nil }
        let left = boxRect.left
        let top = boxRect.top
        let right = boxRect.right
        let bottom = boxRect.bottom
        let boxArea = boxRect.area
        let outsideArea = max(width * height - boxArea, 1)
        var foreground = 0
        var inside = 0
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for y in 0..<height {
            for x in 0..<width where alpha[y * width + x] >= 128 {
                foreground += 1
                minX = min(minX, x)
                minY = min(minY, y)
                maxX = max(maxX, x)
                maxY = max(maxY, y)
                if x >= left && x < right && y >= top && y < bottom { inside += 1 }
            }
        }
        guard foreground > 0, maxX >= minX, maxY >= minY else {
            return FishMaskMeasurements(
                foregroundPixelCount: 0,
                foregroundAreaRatio: 0,
                bboxIntersectionOverUnion: 0,
                detectorBoxCoverage: 0,
                foregroundWithinDetectorBoxShare: 0,
                bounds: nil
            )
        }
        let union = boxArea + foreground - inside
        let maskBounds = NormalizedFishBox(
            x1: Float(minX) / Float(width),
            y1: Float(minY) / Float(height),
            x2: Float(maxX + 1) / Float(width),
            y2: Float(maxY + 1) / Float(height)
        )
        return FishMaskMeasurements(
            foregroundPixelCount: foreground,
            foregroundAreaRatio: Double(foreground) / Double(width * height),
            bboxIntersectionOverUnion: union > 0 ? Double(inside) / Double(union) : 0,
            detectorBoxCoverage: Double(inside) / Double(boxArea),
            foregroundWithinDetectorBoxShare: Double(inside) / Double(foreground),
            bounds: maskBounds
        )
    }

    private nonisolated static func writeArtifacts(
        candidate: ForegroundMaskCandidate,
        originalImage: CGImage,
        directory: URL
    ) throws -> [String] {
        try Task.checkCancellation()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let rawName = "foreground-instance-raw-mask.png"
        let alphaName = "foreground-instance-restored-alpha-mask.png"
        let overlayName = "foreground-instance-overlay.png"
        let rawMask = CIImage(cvPixelBuffer: candidate.buffer)
        let context = CIContext()
        guard let rawCG = context.createCGImage(rawMask, from: rawMask.extent),
              let rawPNG = pngData(rawCG),
              let alphaCG = alphaMaskImage(candidate.alpha, width: originalImage.width, height: originalImage.height),
              let alphaPNG = pngData(alphaCG),
              let restored = restoredMaskImage(from: candidate.buffer, width: originalImage.width, height: originalImage.height)
        else { throw ForegroundMaskArtifactError.encodeFailed }
        let bounds = CGRect(x: 0, y: 0, width: originalImage.width, height: originalImage.height)
        let overlayColor = CIImage(color: CIColor(red: 0.02, green: 0.88, blue: 0.24, alpha: 0.58)).cropped(to: bounds)
        let masked = overlayColor.applyingFilter("CIBlendWithMask", parameters: [kCIInputMaskImageKey: restored])
        let composite = masked.composited(over: CIImage(cgImage: originalImage))
        guard let overlayCG = context.createCGImage(composite, from: bounds),
              let overlayPNG = pngData(overlayCG)
        else { throw ForegroundMaskArtifactError.encodeFailed }
        try Task.checkCancellation()
        try rawPNG.write(to: directory.appendingPathComponent(rawName), options: .atomic)
        try alphaPNG.write(to: directory.appendingPathComponent(alphaName), options: .atomic)
        try overlayPNG.write(to: directory.appendingPathComponent(overlayName), options: .atomic)
        return [rawName, alphaName, overlayName]
    }

    private nonisolated static func alphaMaskImage(_ alpha: Data, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0, alpha.count == width * height else { return nil }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        for index in alpha.indices {
            let value = alpha[index]
            let offset = index * 4
            rgba[offset] = value
            rgba[offset + 1] = value
            rgba[offset + 2] = value
            rgba[offset + 3] = value
        }
        let data = Data(rgba)
        guard let provider = CGDataProvider(data: data as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        return CGImage(
            width: width,
            height: height,
            bitsPerComponent: 8,
            bitsPerPixel: 32,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
            provider: provider,
            decode: nil,
            shouldInterpolate: false,
            intent: .defaultIntent
        )
    }

    private nonisolated static func pngData(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, "public.png" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    private nonisolated static func evidenceDirectory(for attemptID: UUID) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionForegroundInstance", isDirectory: true)
            .appendingPathComponent(attemptID.uuidString.lowercased(), isDirectory: true)
    }

    private nonisolated static func removeArtifacts(_ names: [String], attemptID: UUID) {
        let directory = evidenceDirectory(for: attemptID)
        for name in names where URL(fileURLWithPath: name).lastPathComponent == name {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private nonisolated static func failure(
        _ request: FishMaskRequest,
        code: String,
        startedAt: TimeInterval,
        requestStarted: Bool = false
    ) -> FishMaskResult {
        FishMaskResult(
            providerName: "Vision Foreground Instance",
            providerVersion: version,
            attemptID: request.attemptID,
            photoSHA256: request.photo.imageSHA256,
            sourceImageWidth: nil,
            sourceImageHeight: nil,
            maskAlpha: nil,
            maskWidth: nil,
            maskHeight: nil,
            coordinateSpace: .originalImageNormalizedTopLeft,
            orientation: "EXIF_NORMALIZED_UPRIGHT",
            maskPixelCount: nil,
            maskBoundingBox: nil,
            detectorBBoxIoU: nil,
            detectorBBoxCoverage: nil,
            foregroundWithinDetectorBBoxShare: nil,
            foregroundAreaRatio: nil,
            durationMilliseconds: elapsedMilliseconds(since: startedAt),
            requestStarted: requestStarted,
            associationStatus: .notRun,
            qualityGateStatus: .rejected,
            qualityFailureCode: nil,
            artifactFileNames: [],
            failureCode: code
        )
    }

    private nonisolated static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private nonisolated static func errorCode(_ error: Error) -> String {
        let value = error as NSError
        return "VISION_ERROR_\(value.code)"
    }

    private nonisolated static func elapsedMilliseconds(since startedAt: TimeInterval) -> Double {
        max(0, ProcessInfo.processInfo.systemUptime - startedAt) * 1_000
    }
}

private actor ForegroundInstanceRequestGate {
    private var hasUnresolvedRequest = false

    func begin() -> Bool {
        guard !hasUnresolvedRequest else { return false }
        hasUnresolvedRequest = true
        return true
    }

    func finish() {
        hasUnresolvedRequest = false
    }
}

private enum ForegroundInstanceOutcome: Sendable {
    case completed(FishMaskResult)
    case cancelled
    case timedOut
}

private struct ForegroundMaskCandidate {
    let index: Int
    let buffer: CVPixelBuffer
    let alpha: Data
    let measurements: FishMaskMeasurements
}

private enum ForegroundMaskArtifactError: Error {
    case encodeFailed
}
