#if compiler(>=6.2)
import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import ImageIO
import YujianDomain

@available(iOS 27.0, *)
enum VisionSeedBoxPOCRunner {
    static func run(photo: PhotoDraft, result: NativeRecognitionResult) async -> String {
        let context = result.timingContext
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionSeedBoxPOC", isDirectory: true)
            .appendingPathComponent(context.attemptID.uuidString.lowercased(), isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        guard result.assessment.status == .ready,
              let detection = result.assessment.primary,
              detection.box.isValid
        else {
            await recordSkippedVisionStages(context: context, reason: .qualityGateRejected)
            let report = attemptReport(
                context: context,
                result: result,
                assetStatusBefore: "NOT_CHECKED_QUALITY_GATE_REJECTED",
                inputImageWidth: nil,
                inputImageHeight: nil,
                modes: []
            )
            write(report: report, to: directory)
            return "NOT_RUN_QUALITY_GATE_\(result.assessment.status.rawValue)"
        }

        let canonicalImage: CanonicalRGBImage
        let cgImage: CGImage
        do {
            canonicalImage = try CanonicalRGBImage.decode(photo.data)
            cgImage = try makeCGImage(from: canonicalImage)
        } catch {
            await recordSkippedVisionStages(context: context, reason: .invalidInput)
            let report = attemptReport(
                context: context,
                result: result,
                assetStatusBefore: "NOT_CHECKED_IMAGE_DECODE_FAILED",
                inputImageWidth: nil,
                inputImageHeight: nil,
                modes: []
            )
            write(report: report, to: directory)
            return "IMAGE_DECODE_FAILED_\(String(describing: type(of: error)))"
        }

        let topLeftBox = CGRect(
            x: CGFloat(detection.box.x1),
            y: CGFloat(detection.box.y1),
            width: CGFloat(detection.box.width),
            height: CGFloat(detection.box.height)
        )
        let seedBox = VisionSeedBoxPOC.visionSeedBox(fromTopLeft: topLeftBox)
        let apiRevision = VisionSeedBoxPOC.apiRevisionDescription(seedBox: seedBox)
        let assetStartedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_status_before")
        let assetStatusBefore = await VisionSeedBoxPOC.assetStatus(seedBox: seedBox)
        let assetEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC",
            stage: .visionAssetStatus,
            startedAt: assetStartedAt,
            endedAt: assetEndedAt
        )
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_status_after")

        let assetDownloadStartedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_download_before")
        var assetDownloadStatus = "NOT_REQUIRED_ALREADY_READY"
        var assetDownloadFailureCode: String?
        if assetStatusBefore != .ready {
            do {
                try await VisionSeedBoxPOC.downloadAssets(seedBox: seedBox)
                assetDownloadStatus = "DOWNLOAD_COMPLETED"
            } catch {
                assetDownloadStatus = "DOWNLOAD_FAILED"
                assetDownloadFailureCode = String(describing: type(of: error))
            }
        }
        let assetDownloadEndedAt = RecognitionTimepoint.now
        let assetDownloadDuration = assetDownloadStartedAt.durationMilliseconds(until: assetDownloadEndedAt)
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_download_after")
        let assetDownloadTimingStatus: RecognitionTimingStatus
        let assetDownloadFailureReason: RecognitionFailureReason?
        switch assetDownloadStatus {
        case "NOT_REQUIRED_ALREADY_READY":
            assetDownloadTimingStatus = .skipped
            assetDownloadFailureReason = .assetsAlreadyReady
        case "DOWNLOAD_COMPLETED":
            assetDownloadTimingStatus = .success
            assetDownloadFailureReason = nil
        default:
            assetDownloadTimingStatus = .failure
            assetDownloadFailureReason = .assetDownloadFailed
        }
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC",
            stage: .visionAssetDownload,
            startedAt: assetDownloadStartedAt,
            endedAt: assetDownloadEndedAt,
            status: assetDownloadTimingStatus,
            failureReason: assetDownloadFailureReason
        )
        let assetStatusAfterDownloadStartedAt = RecognitionTimepoint.now
        let assetStatusAfterDownload = await VisionSeedBoxPOC.assetStatus(seedBox: seedBox)
        let assetStatusAfterDownloadEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC_AFTER_ASSET_DOWNLOAD",
            stage: .visionAssetStatus,
            startedAt: assetStatusAfterDownloadStartedAt,
            endedAt: assetStatusAfterDownloadEndedAt
        )

        var modes: [VisionSeedBoxModeEvidence] = []
        for quality in VisionSeedBoxQuality.allCases {
            let modeStartedAt = RecognitionTimepoint.now
            if assetDownloadStatus == "DOWNLOAD_FAILED" {
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .visionQualityLevel,
                    startedAt: modeStartedAt,
                    endedAt: modeStartedAt,
                    status: .skipped,
                    failureReason: .assetDownloadFailed
                )
                await RecognitionDiagnostics.recordSkipped(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .visionSegmentation,
                    reason: .assetDownloadFailed
                )
                await RecognitionDiagnostics.recordSkipped(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .maskOutputReady,
                    reason: .assetDownloadFailed
                )
                modes.append(.assetUnavailable(
                    quality: quality,
                    apiRevision: apiRevision,
                    failureCode: assetDownloadFailureCode ?? "ASSET_DOWNLOAD_FAILED"
                ))
                continue
            }
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                stage: .visionQualityLevel,
                startedAt: modeStartedAt,
                endedAt: modeStartedAt
            )
            await RecognitionDiagnostics.recordMemory(
                context: context,
                phase: "vision_\(quality.rawValue)_before"
            )

            let requestStartedAt = RecognitionTimepoint.now
            let pocResult: VisionSeedBoxPOCResult?
            do {
                pocResult = try await VisionSeedBoxPOC.segment(
                    image: cgImage,
                    detectorBoxTopLeft: topLeftBox,
                    quality: quality
                )
            } catch {
                let requestEndedAt = RecognitionTimepoint.now
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .visionSegmentation,
                    startedAt: requestStartedAt,
                    endedAt: requestEndedAt,
                    status: .failure,
                    failureReason: .runtimeUnavailable
                )
                modes.append(.failed(
                    quality: quality,
                    apiRevision: apiRevision,
                    duration: requestStartedAt.durationMilliseconds(until: requestEndedAt),
                    failureCode: String(describing: type(of: error))
                ))
                await RecognitionDiagnostics.recordMemory(
                    context: context,
                    phase: "vision_\(quality.rawValue)_after"
                )
                continue
            }

            let requestEndedAt = RecognitionTimepoint.now
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                stage: .visionSegmentation,
                startedAt: requestStartedAt,
                endedAt: requestEndedAt
            )
            guard let maskPixelBuffer = pocResult?.maskPixelBuffer else {
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .maskOutputReady,
                    startedAt: requestStartedAt,
                    endedAt: requestEndedAt,
                    status: .failure,
                    failureReason: .runtimeUnavailable
                )
                modes.append(.unavailable(
                    quality: quality,
                    apiRevision: apiRevision,
                    duration: requestStartedAt.durationMilliseconds(until: requestEndedAt)
                ))
                await RecognitionDiagnostics.recordMemory(
                    context: context,
                    phase: "vision_\(quality.rawValue)_after"
                )
                continue
            }

            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                stage: .maskOutputReady,
                startedAt: requestStartedAt,
                endedAt: requestEndedAt
            )
            let restoreStartedAt = RecognitionTimepoint.now
            do {
                let artifact = try writeMaskArtifacts(
                    from: maskPixelBuffer,
                    originalImage: cgImage,
                    detectorBox: detection.box,
                    quality: quality,
                    directory: directory
                )
                let restoreEndedAt = RecognitionTimepoint.now
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .maskRestore,
                    startedAt: restoreStartedAt,
                    endedAt: restoreEndedAt
                )
                // There is no reviewed Ground Truth mask set in R1.1. These are
                // geometry diagnostics only and do not admit a production FishPath.
                await RecognitionDiagnostics.recordSkipped(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC",
                    stage: .maskQualityGate,
                    reason: .featureNotImplemented
                )
                modes.append(
                    VisionSeedBoxModeEvidence(
                        qualityLevel: quality.rawValue,
                        status: "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY",
                        apiRevision: pocResult.map { String(describing: $0.revision) } ?? apiRevision,
                        durationMilliseconds: requestStartedAt.durationMilliseconds(until: requestEndedAt),
                        maskWidth: artifact.rawWidth,
                        maskHeight: artifact.rawHeight,
                        restoredWidth: artifact.restoredWidth,
                        restoredHeight: artifact.restoredHeight,
                        pixelFormat: artifact.pixelFormat,
                        foregroundAreaRatio: artifact.foregroundAreaRatio,
                        foregroundWithinDetectorBoxShare: artifact.foregroundWithinBoxShare,
                        detectorBoxForegroundCoverage: artifact.boxForegroundCoverage,
                        outsideBoxForegroundRatio: artifact.outsideBoxForegroundRatio,
                        rawMaskFile: artifact.rawMaskFile,
                        restoredMaskFile: artifact.restoredMaskFile,
                        overlayFile: artifact.overlayFile,
                        failureCode: nil
                    )
                )
            } catch {
                let restoreEndedAt = RecognitionTimepoint.now
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .maskRestore,
                    startedAt: restoreStartedAt,
                    endedAt: restoreEndedAt,
                    status: .failure,
                    failureReason: .inferenceFailed
                )
                modes.append(.artifactFailed(
                    quality: quality,
                    apiRevision: apiRevision,
                    duration: requestStartedAt.durationMilliseconds(until: requestEndedAt),
                    maskWidth: maskPixelBuffer.withUnsafeBuffer { CVPixelBufferGetWidth($0) },
                    maskHeight: maskPixelBuffer.withUnsafeBuffer { CVPixelBufferGetHeight($0) },
                    pixelFormat: maskPixelBuffer.withUnsafeBuffer {
                        String(format: "0x%08x", CVPixelBufferGetPixelFormatType($0))
                    },
                    failureCode: String(describing: type(of: error))
                ))
            }
            await RecognitionDiagnostics.recordMemory(
                context: context,
                phase: "vision_\(quality.rawValue)_after"
            )
        }

        let assetStatusAfterStartedAt = RecognitionTimepoint.now
        let assetStatusAfterValue = await VisionSeedBoxPOC.assetStatus(seedBox: seedBox)
        let assetStatusAfterEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC_AFTER_MODES",
            stage: .visionAssetStatus,
            startedAt: assetStatusAfterStartedAt,
            endedAt: assetStatusAfterEndedAt
        )
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_status_after_modes")

        let report = attemptReport(
            context: context,
            result: result,
            assetStatusBefore: assetStatusBefore.rawValue,
            assetDownloadStatus: assetDownloadStatus,
            assetDownloadDurationMilliseconds: assetDownloadDuration,
            assetDownloadFailureCode: assetDownloadFailureCode,
            assetStatusAfterDownload: assetStatusAfterDownload.rawValue,
            assetStatusAfter: assetStatusAfterValue.rawValue,
            apiRevision: apiRevision,
            inputImageWidth: canonicalImage.width,
            inputImageHeight: canonicalImage.height,
            modes: modes
        )
        write(report: report, to: directory)
        let modeSummary = modes.map { "\($0.qualityLevel)=\($0.status)" }.joined(separator: ",")
        return "asset=\(assetStatusBefore.rawValue)/\(assetDownloadStatus)/\(assetStatusAfterDownload.rawValue)->\(assetStatusAfterValue.rawValue); \(modeSummary)"
    }

    private static func recordSkippedVisionStages(
        context: RecognitionTimingContext,
        reason: RecognitionFailureReason
    ) async {
        for stage in [RecognitionStage.visionAssetStatus, .visionAssetDownload, .visionQualityLevel, .visionSegmentation, .maskOutputReady, .maskRestore, .maskQualityGate] {
            await RecognitionDiagnostics.recordSkipped(
                context: context,
                modelVersion: "APPLE_VISION_SEEDBOX_POC",
                stage: stage,
                reason: reason
            )
        }
    }

    private static func makeCGImage(from image: CanonicalRGBImage) throws -> CGImage {
        let pixels = Data(image.pixels)
        guard let provider = CGDataProvider(data: pixels as CFData),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let cgImage = CGImage(
                width: image.width,
                height: image.height,
                bitsPerComponent: 8,
                bitsPerPixel: 24,
                bytesPerRow: image.width * 3,
                space: colorSpace,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider,
                decode: nil,
                shouldInterpolate: true,
                intent: .defaultIntent
              )
        else {
            throw VisionSeedBoxPOCImageError.unableToCreateCGImage
        }
        return cgImage
    }

    private static func writeMaskArtifacts(
        maskPixelBuffer: CVPixelBuffer,
        originalImage: CGImage,
        detectorBox: NormalizedFishBox,
        quality: VisionSeedBoxQuality,
        directory: URL
    ) throws -> VisionSeedBoxMaskArtifact {
        let rawMaskImage = CIImage(cvPixelBuffer: maskPixelBuffer)
        let rawWidth = CVPixelBufferGetWidth(maskPixelBuffer)
        let rawHeight = CVPixelBufferGetHeight(maskPixelBuffer)
        guard rawWidth > 0, rawHeight > 0,
              rawMaskImage.extent.width > 0, rawMaskImage.extent.height > 0
        else {
            throw VisionSeedBoxPOCImageError.invalidMaskDimensions
        }

        let outputBounds = CGRect(x: 0, y: 0, width: originalImage.width, height: originalImage.height)
        let scaleX = CGFloat(originalImage.width) / rawMaskImage.extent.width
        let scaleY = CGFloat(originalImage.height) / rawMaskImage.extent.height
        let restoredMask = rawMaskImage
            .transformed(by: CGAffineTransform(translationX: -rawMaskImage.extent.minX, y: -rawMaskImage.extent.minY))
            .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
            .cropped(to: outputBounds)
        let overlayColor = CIImage(color: CIColor(red: 0.04, green: 0.88, blue: 0.24, alpha: 0.58))
            .cropped(to: outputBounds)
        let maskedOverlay = overlayColor.applyingFilter(
            "CIBlendWithMask",
            parameters: [kCIInputMaskImageKey: restoredMask]
        )
        let composition = maskedOverlay.composited(over: CIImage(cgImage: originalImage))
        let context = CIContext()
        guard let rawCGImage = context.createCGImage(rawMaskImage, from: rawMaskImage.extent),
              let restoredCGImage = context.createCGImage(restoredMask, from: outputBounds),
              let overlayCGImage = context.createCGImage(composition, from: outputBounds)
        else {
            throw VisionSeedBoxPOCImageError.unableToRenderMask
        }

        let prefix = quality.rawValue
        let rawName = "raw-mask-\(prefix).png"
        let restoredName = "restored-mask-\(prefix).png"
        let overlayName = "overlay-\(prefix).png"
        try writePNG(rawCGImage, to: directory.appendingPathComponent(rawName))
        try writePNG(restoredCGImage, to: directory.appendingPathComponent(restoredName))
        try writePNG(overlayCGImage, to: directory.appendingPathComponent(overlayName))

        let stats = maskStatistics(
            restoredCGImage,
            detectorBox: detectorBox
        )
        return VisionSeedBoxMaskArtifact(
            rawWidth: rawWidth,
            rawHeight: rawHeight,
            restoredWidth: originalImage.width,
            restoredHeight: originalImage.height,
            pixelFormat: String(format: "0x%08x", CVPixelBufferGetPixelFormatType(maskPixelBuffer)),
            foregroundAreaRatio: stats?.foregroundAreaRatio,
            foregroundWithinBoxShare: stats?.foregroundWithinBoxShare,
            boxForegroundCoverage: stats?.boxForegroundCoverage,
            outsideBoxForegroundRatio: stats?.outsideBoxForegroundRatio,
            rawMaskFile: rawName,
            restoredMaskFile: restoredName,
            overlayFile: overlayName
        )
    }

    private static func writeMaskArtifacts(
        from readOnlyPixelBuffer: CVReadOnlyPixelBuffer,
        originalImage: CGImage,
        detectorBox: NormalizedFishBox,
        quality: VisionSeedBoxQuality,
        directory: URL
    ) throws -> VisionSeedBoxMaskArtifact {
        try readOnlyPixelBuffer.withUnsafeBuffer { pixelBuffer in
            try writeMaskArtifacts(
                maskPixelBuffer: pixelBuffer,
                originalImage: originalImage,
                detectorBox: detectorBox,
                quality: quality,
                directory: directory
            )
        }
    }

    private static func maskStatistics(
        _ image: CGImage,
        detectorBox: NormalizedFishBox
    ) -> VisionSeedBoxMaskStatistics? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let rendered = pixels.withUnsafeMutableBytes { buffer -> Bool in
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
        guard rendered else { return nil }

        let threshold: UInt8 = 128
        var foreground = 0
        for value in pixels where value >= threshold { foreground += 1 }
        let box = detectorBox.normalized
        let left = max(0, Int(floor(Double(box.x1) * Double(width))))
        let top = max(0, Int(floor(Double(box.y1) * Double(height))))
        let right = min(width, Int(ceil(Double(box.x2) * Double(width))))
        let bottom = min(height, Int(ceil(Double(box.y2) * Double(height))))
        guard right > left, bottom > top else { return nil }

        var inBoxForeground = 0
        var outsideForeground = 0
        let boxArea = (right - left) * (bottom - top)
        let outsideArea = max(width * height - boxArea, 1)
        for y in 0..<height {
            for x in 0..<width {
                guard pixels[y * width + x] >= threshold else { continue }
                if x >= left && x < right && y >= top && y < bottom {
                    inBoxForeground += 1
                } else {
                    outsideForeground += 1
                }
            }
        }
        let totalForeground = max(foreground, 1)
        return VisionSeedBoxMaskStatistics(
            foregroundAreaRatio: Double(foreground) / Double(width * height),
            foregroundWithinBoxShare: Double(inBoxForeground) / Double(totalForeground),
            boxForegroundCoverage: Double(inBoxForeground) / Double(boxArea),
            outsideBoxForegroundRatio: Double(outsideForeground) / Double(outsideArea)
        )
    }

    private static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw VisionSeedBoxPOCImageError.unableToWritePNG
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw VisionSeedBoxPOCImageError.unableToWritePNG
        }
    }

    private static func attemptReport(
        context: RecognitionTimingContext,
        result: NativeRecognitionResult,
        assetStatusBefore: String,
        assetDownloadStatus: String = "NOT_RUN",
        assetDownloadDurationMilliseconds: Double? = nil,
        assetDownloadFailureCode: String? = nil,
        assetStatusAfterDownload: String = "NOT_CHECKED",
        assetStatusAfter: String? = nil,
        apiRevision: String? = nil,
        inputImageWidth: Int?,
        inputImageHeight: Int?,
        modes: [VisionSeedBoxModeEvidence]
    ) -> [String: Any] {
        let box = result.assessment.primary?.box.normalized
        let visionBox = box.map {
            VisionSeedBoxPOC.visionSeedBox(fromTopLeft: CGRect(
                x: CGFloat($0.x1),
                y: CGFloat($0.y1),
                width: CGFloat($0.width),
                height: CGFloat($0.height)
            ))
        }
        #if targetEnvironment(simulator)
        let runtimeKind = "SIMULATOR"
        #else
        let runtimeKind = "DEVICE"
        #endif
        let reportStatus: String
        if modes.contains(where: { $0.status.hasPrefix("MASK_OUTPUT") }) {
            reportStatus = "SEEDBOX_RUNTIME_MASKS_RETURNED"
        } else if assetDownloadStatus == "DOWNLOAD_FAILED" {
            reportStatus = "SEEDBOX_ASSET_DOWNLOAD_FAILED"
        } else if modes.isEmpty {
            reportStatus = "SEEDBOX_RUNTIME_NOT_RUN"
        } else {
            reportStatus = "THREE_QUALITY_REQUESTS_RAN_NO_MASK_CONFIRMED"
        }
        return [
            "schema_version": 1,
            "status": reportStatus,
            "session_id": context.sessionID.uuidString.lowercased(),
            "attempt_id": context.attemptID.uuidString.lowercased(),
            "image_id": context.imageID,
            "photo_sha256": context.photoSHA256,
            "source_sha": context.sourceSHA as Any? ?? NSNull(),
            "runtime": [
                "kind": runtimeKind,
                "operating_system": ProcessInfo.processInfo.operatingSystemVersionString
            ],
            "detector_model_id": result.detectorModelVersion,
            "detector_model_sha256": result.detectorModelSHA256,
            "input_image_width": inputImageWidth as Any? ?? NSNull(),
            "input_image_height": inputImageHeight as Any? ?? NSNull(),
            "detector_bbox_xyxy_normalized_top_left": box.map {
                [Double($0.x1), Double($0.y1), Double($0.x2), Double($0.y2)] as [Double]
            } as Any? ?? NSNull(),
            "vision_seed_box_xywh_normalized_bottom_left": visionBox.map {
                [Double($0.origin.x), Double($0.origin.y), Double($0.width), Double($0.height)] as [Double]
            } as Any? ?? NSNull(),
            "vision_asset_status_before": assetStatusBefore,
            "vision_asset_download_status": assetDownloadStatus,
            "vision_asset_download_duration_ms": assetDownloadDurationMilliseconds as Any? ?? NSNull(),
            "vision_asset_download_failure_code": assetDownloadFailureCode as Any? ?? NSNull(),
            "vision_asset_status_after_download": assetStatusAfterDownload,
            "vision_asset_status_after": assetStatusAfter as Any? ?? NSNull(),
            "vision_api_revision": apiRevision as Any? ?? NSNull(),
            "quality_modes_count": modes.count,
            "foreground_threshold_uint8": 128,
            "first_request_includes_possible_asset_download": false,
            "download_time_included_in_quality_request_duration": false,
            "ground_truth_quality_evaluation": "NOT_RUN_NO_REVIEWED_45_PHOTO_MASK_DATASET",
            "production_mask_admitted": false,
            "quality_modes": modes.map(\.dictionary)
        ]
    }

    private static func write(report: [String: Any], to directory: URL) {
        guard JSONSerialization.isValidJSONObject(report),
              let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        else { return }
        try? data.write(to: directory.appendingPathComponent("vision-seedbox-poc.json"), options: .atomic)
    }
}

private struct VisionSeedBoxMaskArtifact: Sendable {
    let rawWidth: Int
    let rawHeight: Int
    let restoredWidth: Int
    let restoredHeight: Int
    let pixelFormat: String
    let foregroundAreaRatio: Double?
    let foregroundWithinBoxShare: Double?
    let boxForegroundCoverage: Double?
    let outsideBoxForegroundRatio: Double?
    let rawMaskFile: String
    let restoredMaskFile: String
    let overlayFile: String
}

private struct VisionSeedBoxMaskStatistics {
    let foregroundAreaRatio: Double
    let foregroundWithinBoxShare: Double
    let boxForegroundCoverage: Double
    let outsideBoxForegroundRatio: Double
}

@available(iOS 27.0, *)
private struct VisionSeedBoxModeEvidence {
    let qualityLevel: String
    let status: String
    let apiRevision: String?
    let durationMilliseconds: Double
    let maskWidth: Int?
    let maskHeight: Int?
    let restoredWidth: Int?
    let restoredHeight: Int?
    let pixelFormat: String?
    let foregroundAreaRatio: Double?
    let foregroundWithinDetectorBoxShare: Double?
    let detectorBoxForegroundCoverage: Double?
    let outsideBoxForegroundRatio: Double?
    let rawMaskFile: String?
    let restoredMaskFile: String?
    let overlayFile: String?
    let failureCode: String?

    static func unavailable(quality: VisionSeedBoxQuality, apiRevision: String, duration: Double) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "NO_MASK_OBSERVATION",
            apiRevision: apiRevision,
            durationMilliseconds: duration,
            maskWidth: nil,
            maskHeight: nil,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: nil,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: "NO_MASK_OBSERVATION"
        )
    }

    static func assetUnavailable(
        quality: VisionSeedBoxQuality,
        apiRevision: String,
        failureCode: String
    ) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "ASSET_DOWNLOAD_FAILED",
            apiRevision: apiRevision,
            durationMilliseconds: 0,
            maskWidth: nil,
            maskHeight: nil,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: nil,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: failureCode
        )
    }

    static func failed(quality: VisionSeedBoxQuality, apiRevision: String, duration: Double, failureCode: String) -> Self {
        let evidence = unavailable(quality: quality, apiRevision: apiRevision, duration: duration)
        return Self(
            qualityLevel: evidence.qualityLevel,
            status: "REQUEST_FAILED",
            apiRevision: evidence.apiRevision,
            durationMilliseconds: evidence.durationMilliseconds,
            maskWidth: evidence.maskWidth,
            maskHeight: evidence.maskHeight,
            restoredWidth: evidence.restoredWidth,
            restoredHeight: evidence.restoredHeight,
            pixelFormat: evidence.pixelFormat,
            foregroundAreaRatio: evidence.foregroundAreaRatio,
            foregroundWithinDetectorBoxShare: evidence.foregroundWithinDetectorBoxShare,
            detectorBoxForegroundCoverage: evidence.detectorBoxForegroundCoverage,
            outsideBoxForegroundRatio: evidence.outsideBoxForegroundRatio,
            rawMaskFile: evidence.rawMaskFile,
            restoredMaskFile: evidence.restoredMaskFile,
            overlayFile: evidence.overlayFile,
            failureCode: failureCode
        )
    }

    static func artifactFailed(
        quality: VisionSeedBoxQuality,
        apiRevision: String,
        duration: Double,
        maskWidth: Int,
        maskHeight: Int,
        pixelFormat: String,
        failureCode: String
    ) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "MASK_OUTPUT_RETURNED_ARTIFACT_FAILED",
            apiRevision: apiRevision,
            durationMilliseconds: duration,
            maskWidth: maskWidth,
            maskHeight: maskHeight,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: pixelFormat,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: failureCode
        )
    }

    var dictionary: [String: Any] {
        [
            "quality_level": qualityLevel,
            "status": status,
            "api_revision": apiRevision as Any? ?? NSNull(),
            "duration_ms": durationMilliseconds,
            "mask_width": maskWidth as Any? ?? NSNull(),
            "mask_height": maskHeight as Any? ?? NSNull(),
            "restored_width": restoredWidth as Any? ?? NSNull(),
            "restored_height": restoredHeight as Any? ?? NSNull(),
            "pixel_format": pixelFormat as Any? ?? NSNull(),
            "foreground_area_ratio": foregroundAreaRatio as Any? ?? NSNull(),
            "foreground_within_detector_box_share": foregroundWithinDetectorBoxShare as Any? ?? NSNull(),
            "detector_box_foreground_coverage": detectorBoxForegroundCoverage as Any? ?? NSNull(),
            "outside_box_foreground_ratio": outsideBoxForegroundRatio as Any? ?? NSNull(),
            "raw_mask_file": rawMaskFile as Any? ?? NSNull(),
            "restored_mask_file": restoredMaskFile as Any? ?? NSNull(),
            "overlay_file": overlayFile as Any? ?? NSNull(),
            "failure_code": failureCode as Any? ?? NSNull()
        ]
    }
}

private enum VisionSeedBoxPOCImageError: Error {
    case unableToCreateCGImage
    case invalidMaskDimensions
    case unableToRenderMask
    case unableToWritePNG
}
#endif
