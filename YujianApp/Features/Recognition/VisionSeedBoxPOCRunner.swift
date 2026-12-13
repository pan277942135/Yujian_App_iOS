#if compiler(>=6.2)
import CoreGraphics
import CoreImage
import CoreVideo
import Darwin
import Foundation
import ImageIO
import Vision
import YujianDomain

@available(iOS 27.0, *)
enum VisionSeedBoxPOCRunner {
    private static let assetStatusQueryMaxMilliseconds = 2_000
    private static let assetReadyWaitMaxMilliseconds = 120_000
    private static let foregroundInstanceRequestMaxMilliseconds = 30_000

    static func displayableOverlayData(
        attemptID: UUID,
        expectedPhotoSHA256: String
    ) -> Data? {
        let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionSeedBoxPOC", isDirectory: true)
            .appendingPathComponent(attemptID.uuidString.lowercased(), isDirectory: true)
        let reportURL = directory.appendingPathComponent("vision-seedbox-poc.json")
        guard let data = try? Data(contentsOf: reportURL),
              let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (report["attempt_id"] as? String)?.lowercased() == attemptID.uuidString.lowercased(),
              report["photo_sha256"] as? String == expectedPhotoSHA256
        else {
            return nil
        }

        var overlayNames: [String] = []
        let qualityModes = report["quality_modes"] as? [[String: Any]] ?? []
        overlayNames.append(contentsOf: qualityModes.compactMap { mode in
            guard mode["status"] as? String == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" else { return nil }
            return mode["overlay_file"] as? String
        })
        if let foreground = report["foreground_instance_mask"] as? [String: Any],
           foreground["status"] as? String == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY",
           let name = foreground["overlay_file"] as? String {
            overlayNames.append(name)
        }

        for name in overlayNames where name.hasPrefix("overlay-") && name.hasSuffix(".png")
            && URL(fileURLWithPath: name).lastPathComponent == name {
            let overlayURL = directory.appendingPathComponent(name)
            guard let overlayData = try? Data(contentsOf: overlayURL),
                  overlayData.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
            else { continue }
            return overlayData
        }
        return nil
    }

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
        let statusTimelineStartedAt = RecognitionTimepoint.now
        var assetStatusTimeline: [[String: Any]] = []
        var visionFailures: [[String: Any]] = []
        let assetStartedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_status_before")
        let assetStatusBeforeResult = await queryAssetStatus(
            seedBox: seedBox,
            deadlineUptimeSeconds: ProcessInfo.processInfo.systemUptime
                + Double(assetStatusQueryMaxMilliseconds) / 1_000
        )
        let assetStatusBeforeSnapshot = assetStatusSnapshot(from: assetStatusBeforeResult)
        let assetStatusBefore = assetStatusBeforeSnapshot.status
        assetStatusTimeline.append(assetStatusRecord(
            phase: "before_download",
            snapshot: assetStatusBeforeSnapshot,
            startedAt: statusTimelineStartedAt
        ))
        if let error = assetStatusBeforeSnapshot.error {
            visionFailures.append(["phase": "asset_status_before", "error": error.dictionary])
        }
        let assetEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC",
            stage: .visionAssetStatus,
            startedAt: assetStartedAt,
            endedAt: assetEndedAt,
            status: timingStatus(for: assetStatusBeforeSnapshot),
            failureReason: timingFailureReason(for: assetStatusBeforeSnapshot)
        )
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_status_after")

        let assetDownloadStartedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_asset_download_before")
        var assetDownloadStatus = "NOT_REQUIRED_ALREADY_READY"
        var assetDownloadFailureCode: String?
        var assetDownloadFailure: VisionErrorDetails?
        if assetStatusBeforeSnapshot.queryState == .timedOut {
            assetDownloadStatus = "ASSET_STATUS_QUERY_TIMEOUT"
            assetDownloadFailureCode = "STATUS_QUERY_TIMED_OUT_BEFORE_DOWNLOAD"
            assetDownloadFailure = assetStatusBeforeSnapshot.error
        } else if assetStatusBeforeSnapshot.queryState == .cancelled {
            assetDownloadStatus = "ASSET_STATUS_QUERY_CANCELLED"
            assetDownloadFailureCode = "STATUS_QUERY_CANCELLED_BEFORE_DOWNLOAD"
            assetDownloadFailure = assetStatusBeforeSnapshot.error
        } else if Task.isCancelled {
            assetDownloadStatus = "ASSET_STATUS_QUERY_CANCELLED"
            assetDownloadFailureCode = "USER_CANCELLED_BEFORE_DOWNLOAD"
        } else if assetStatusBefore != .ready {
            do {
                try await VisionSeedBoxPOC.downloadAssets(seedBox: seedBox)
                assetDownloadStatus = "DOWNLOAD_COMPLETED"
            } catch {
                assetDownloadStatus = "DOWNLOAD_FAILED"
                assetDownloadFailure = VisionErrorDetails(error: error)
                assetDownloadFailureCode = "\(assetDownloadFailure!.domain):\(assetDownloadFailure!.code)"
                visionFailures.append(["phase": "asset_download", "error": assetDownloadFailure!.dictionary])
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
        case "ASSET_STATUS_QUERY_TIMEOUT", "ASSET_STATUS_QUERY_CANCELLED":
            assetDownloadTimingStatus = .skipped
            assetDownloadFailureReason = assetDownloadStatus == "ASSET_STATUS_QUERY_CANCELLED"
                ? .userCancelled
                : .runtimeUnavailable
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
        let assetReadyWaitStartedAt = RecognitionTimepoint.now
        let assetReadyWaitDeadline = assetReadyWaitStartedAt.uptimeSeconds
            + Double(assetReadyWaitMaxMilliseconds) / 1_000
        let assetStatusAfterDownloadStartedAt = assetReadyWaitStartedAt
        let assetStatusAfterDownloadResult: AssetStatusQueryResult
        let preflightQueryFailed = assetDownloadStatus == "ASSET_STATUS_QUERY_TIMEOUT"
            || assetDownloadStatus == "ASSET_STATUS_QUERY_CANCELLED"
        if preflightQueryFailed {
            assetStatusAfterDownloadResult = .snapshot(
                assetStatusBeforeSnapshot,
                completedAtUptimeSeconds: ProcessInfo.processInfo.systemUptime
            )
        } else {
            assetStatusAfterDownloadResult = await queryAssetStatus(
                seedBox: seedBox,
                deadlineUptimeSeconds: assetReadyWaitDeadline
            )
        }
        let assetStatusAfterDownloadSnapshot = assetStatusSnapshot(from: assetStatusAfterDownloadResult)
        if !preflightQueryFailed {
            assetStatusTimeline.append(assetStatusRecord(
                phase: "immediately_after_download",
                snapshot: assetStatusAfterDownloadSnapshot,
                startedAt: statusTimelineStartedAt
            ))
        }
        if let error = assetStatusAfterDownloadSnapshot.error {
            visionFailures.append(["phase": "asset_status_after_download", "error": error.dictionary])
        }
        let assetStatusAfterDownloadEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_SEEDBOX_POC_AFTER_ASSET_DOWNLOAD",
            stage: .visionAssetStatus,
            startedAt: assetStatusAfterDownloadStartedAt,
            endedAt: assetStatusAfterDownloadEndedAt,
            status: timingStatus(for: assetStatusAfterDownloadSnapshot),
            failureReason: timingFailureReason(for: assetStatusAfterDownloadSnapshot)
        )

        var assetStatusAfterWaitSnapshot = assetStatusAfterDownloadSnapshot
        var readyPoll = 0
        if assetDownloadStatus != "DOWNLOAD_FAILED",
           assetStatusAfterWaitSnapshot.queryState == .returned,
           assetStatusAfterWaitSnapshot.status != .ready {
            while true {
                guard !Task.isCancelled else { break }
                let sleepNanoseconds = min(500_000_000, remainingNanoseconds(until: assetReadyWaitDeadline))
                guard sleepNanoseconds > 0 else { break }
                do {
                    try await Task.sleep(nanoseconds: sleepNanoseconds)
                } catch {
                    break
                }
                guard ProcessInfo.processInfo.systemUptime < assetReadyWaitDeadline else { break }
                readyPoll += 1
                let pollResult = await queryAssetStatus(
                    seedBox: seedBox,
                    deadlineUptimeSeconds: assetReadyWaitDeadline
                )
                assetStatusAfterWaitSnapshot = assetStatusSnapshot(from: pollResult)
                assetStatusTimeline.append(assetStatusRecord(
                    phase: "ready_poll_\(readyPoll)",
                    snapshot: assetStatusAfterWaitSnapshot,
                    startedAt: statusTimelineStartedAt
                ))
                if let error = assetStatusAfterWaitSnapshot.error {
                    visionFailures.append(["phase": "asset_status_poll_\(readyPoll)", "error": error.dictionary])
                }
                if assetStatusAfterWaitSnapshot.queryState != .returned
                    || assetStatusAfterWaitSnapshot.status == .ready
                    || assetStatusAfterWaitSnapshot.status == .error {
                    break
                }
            }
        }
        let assetReadyWaitEndedAt = RecognitionTimepoint.now
        let assetReadyWaitDurationMilliseconds = assetReadyWaitStartedAt.durationMilliseconds(until: assetReadyWaitEndedAt)

        let assetReadyWaitOutcome: String
        if Task.isCancelled || assetStatusAfterWaitSnapshot.queryState == .cancelled {
            assetReadyWaitOutcome = "WAIT_CANCELLED"
        } else if assetStatusAfterWaitSnapshot.queryTimedOut {
            assetReadyWaitOutcome = "ASSET_STATUS_QUERY_TIMEOUT"
        } else if assetStatusAfterWaitSnapshot.status == .ready {
            assetReadyWaitOutcome = assetStatusBefore == .ready ? "ALREADY_READY" : "READY_AFTER_DOWNLOAD_OR_POLL"
        } else if assetStatusAfterWaitSnapshot.status == .error {
            assetReadyWaitOutcome = "ASSET_ERROR"
        } else if Task.isCancelled {
            assetReadyWaitOutcome = "WAIT_CANCELLED"
        } else {
            assetReadyWaitOutcome = "ASSET_NOT_READY_TIMEOUT"
        }

        var modes: [VisionSeedBoxModeEvidence] = []
        for quality in VisionSeedBoxQuality.allCases {
            let modeStartedAt = RecognitionTimepoint.now
            if Task.isCancelled {
                await recordSkippedQuality(
                    context: context,
                    quality: quality,
                    reason: .userCancelled,
                    startedAt: modeStartedAt
                )
                modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                continue
            }
            if assetDownloadStatus == "DOWNLOAD_FAILED" {
                if quality != .fast {
                    modes.append(.skippedSingleFastPolicy(quality: quality, apiRevision: apiRevision))
                    continue
                }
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
            if assetStatusAfterWaitSnapshot.status != .ready {
                await RecognitionDiagnostics.record(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .visionQualityLevel,
                    startedAt: modeStartedAt,
                    endedAt: modeStartedAt,
                    status: .skipped,
                    failureReason: .runtimeUnavailable
                )
                await RecognitionDiagnostics.recordSkipped(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .visionSegmentation,
                    reason: .runtimeUnavailable
                )
                await RecognitionDiagnostics.recordSkipped(
                    context: context,
                    modelVersion: "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())",
                    stage: .maskOutputReady,
                    reason: .runtimeUnavailable
                )
                modes.append(.assetNotReady(
                    quality: quality,
                    apiRevision: apiRevision,
                    status: assetStatusAfterWaitSnapshot.status.rawValue
                ))
                continue
            }
            if quality != .fast {
                modes.append(.skippedSingleFastPolicy(quality: quality, apiRevision: apiRevision))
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
                try Task.checkCancellation()
                pocResult = try await VisionSeedBoxPOC.segment(
                    image: cgImage,
                    detectorBoxTopLeft: topLeftBox,
                    quality: quality
                )
            } catch {
                if Task.isCancelled {
                    await recordSkippedQuality(
                        context: context,
                        quality: quality,
                        reason: .userCancelled,
                        startedAt: modeStartedAt
                    )
                    modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                    break
                }
                let requestEndedAt = RecognitionTimepoint.now
                let errorDetails = VisionErrorDetails(error: error)
                visionFailures.append([
                    "phase": "seedbox_\(quality.rawValue)",
                    "error": errorDetails.dictionary,
                ])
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
                    failureCode: "\(errorDetails.domain):\(errorDetails.code)"
                ))
                await RecognitionDiagnostics.recordMemory(
                    context: context,
                    phase: "vision_\(quality.rawValue)_after"
                )
                continue
            }

            guard !Task.isCancelled else {
                await recordSkippedQuality(
                    context: context,
                    quality: quality,
                    reason: .userCancelled,
                    startedAt: modeStartedAt
                )
                modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                break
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
            guard !Task.isCancelled else {
                removeMaskArtifacts(prefix: quality.rawValue, in: directory)
                await recordSkippedQuality(
                    context: context,
                    quality: quality,
                    reason: .userCancelled,
                    startedAt: modeStartedAt
                )
                modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                break
            }
            let restoreStartedAt = RecognitionTimepoint.now
            do {
                let artifact = try writeMaskArtifacts(
                    from: maskPixelBuffer,
                    originalImage: cgImage,
                    detectorBox: detection.box,
                    artifactPrefix: quality.rawValue,
                    directory: directory
                )
                guard !Task.isCancelled else {
                    removeMaskArtifacts(prefix: quality.rawValue, in: directory)
                    await recordSkippedQuality(
                        context: context,
                        quality: quality,
                        reason: .userCancelled,
                        startedAt: modeStartedAt
                    )
                    modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                    break
                }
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
                        foregroundPixelCount: artifact.foregroundPixelCount,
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
                if Task.isCancelled {
                    removeMaskArtifacts(prefix: quality.rawValue, in: directory)
                    await recordSkippedQuality(
                        context: context,
                        quality: quality,
                        reason: .userCancelled,
                        startedAt: modeStartedAt
                    )
                    modes.append(.cancelled(quality: quality, apiRevision: apiRevision))
                    break
                }
                removeMaskArtifacts(prefix: quality.rawValue, in: directory)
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

        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_foreground_instance_before")
        var foregroundInstance: VisionForegroundInstanceEvidence
        if Task.isCancelled {
            foregroundInstance = .cancelled
        } else {
            foregroundInstance = await runForegroundInstanceMask(
                image: cgImage,
                detectorBox: detection.box,
                directory: directory
            )
        }
        if Task.isCancelled {
            removeForegroundInstanceArtifacts(in: directory)
            foregroundInstance = .cancelled
        }
        if let requestStartedAt = foregroundInstance.requestStartedAt,
           let requestEndedAt = foregroundInstance.requestEndedAt {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
                stage: .visionSegmentation,
                startedAt: requestStartedAt,
                endedAt: requestEndedAt,
                status: foregroundInstance.status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" ? .success : .failure,
                failureReason: foregroundInstance.status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" ? nil : .runtimeUnavailable
            )
        }
        if let artifactStartedAt = foregroundInstance.artifactStartedAt,
           let artifactEndedAt = foregroundInstance.artifactEndedAt {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
                stage: .maskRestore,
                startedAt: artifactStartedAt,
                endedAt: artifactEndedAt,
                status: foregroundInstance.artifact == nil ? .failure : .success,
                failureReason: foregroundInstance.artifact == nil ? .inferenceFailed : nil
            )
        }
        if foregroundInstance.artifact != nil {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
                stage: .maskOutputReady,
                startedAt: foregroundInstance.requestStartedAt ?? statusTimelineStartedAt,
                endedAt: foregroundInstance.requestEndedAt ?? RecognitionTimepoint.now
            )
        }
        if let error = foregroundInstance.error {
            visionFailures.append(["phase": "foreground_instance_mask", "error": error.dictionary])
        }
        await RecognitionDiagnostics.recordMemory(context: context, phase: "vision_foreground_instance_after")

        let report = attemptReport(
            context: context,
            result: result,
            assetStatusBefore: assetStatusBefore.rawValue,
            assetDownloadStatus: assetDownloadStatus,
            assetDownloadDurationMilliseconds: assetDownloadDuration,
            assetDownloadFailureCode: assetDownloadFailureCode,
            assetStatusAfterDownload: assetStatusAfterDownloadSnapshot.status.rawValue,
            assetStatusAfterWait: assetStatusAfterWaitSnapshot.status.rawValue,
            assetReadyWaitOutcome: assetReadyWaitOutcome,
            assetStatusAfter: assetStatusAfterWaitSnapshot.status.rawValue,
            assetReadyWaitDurationMilliseconds: assetReadyWaitDurationMilliseconds,
            assetStatusTimeline: assetStatusTimeline,
            visionFailures: visionFailures,
            foregroundInstanceMask: foregroundInstance.dictionary,
            apiRevision: apiRevision,
            inputImageWidth: canonicalImage.width,
            inputImageHeight: canonicalImage.height,
            modes: modes
        )
        write(report: report, to: directory)
        let modeSummary = modes.map { "\($0.qualityLevel)=\($0.status)" }.joined(separator: ",")
        return "asset=\(assetStatusBefore.rawValue)/\(assetDownloadStatus)/\(assetStatusAfterDownloadSnapshot.status.rawValue)/wait=\(assetStatusAfterWaitSnapshot.status.rawValue); \(modeSummary)"
    }

    private static func runForegroundInstanceMask(
        image: CGImage,
        detectorBox: NormalizedFishBox,
        directory: URL
    ) async -> VisionForegroundInstanceEvidence {
        let gate = ForegroundVisionRequestGate.shared
        guard await gate.begin() else { return .unresolvedPriorRequest }
        let requestStartedAt = RecognitionTimepoint.now
        let (stream, continuation) = AsyncStream<ForegroundInstanceQueryResult>.makeStream(
            bufferingPolicy: .bufferingOldest(1)
        )
        let requestTask = Task.detached(priority: .userInitiated) { () -> VisionForegroundInstanceEvidence in
            let request = VNGenerateForegroundInstanceMaskRequest()
            request.revision = VNGenerateForegroundInstanceMaskRequestRevision1
            request.preferBackgroundProcessing = false
            let requestHandler = VNImageRequestHandler(
                cgImage: image,
                orientation: .up,
                options: [:]
            )
            do {
                try Task.checkCancellation()
                try requestHandler.perform([request])
                try Task.checkCancellation()
            } catch {
                if Task.isCancelled {
                    return .cancelled
                }
                return VisionForegroundInstanceEvidence(
                    status: "REQUEST_FAILED",
                    apiRevision: request.revision,
                    instanceCount: 0,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: VisionErrorDetails(error: error),
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: RecognitionTimepoint.now,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }
            let requestEndedAt = RecognitionTimepoint.now
            guard let observation = request.results?.first else {
                return VisionForegroundInstanceEvidence(
                    status: "NO_INSTANCE_MASK_OBSERVATION",
                    apiRevision: request.revision,
                    instanceCount: 0,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }
            let instances = observation.allInstances
            guard !instances.isEmpty else {
                return VisionForegroundInstanceEvidence(
                    status: "NO_FOREGROUND_INSTANCES",
                    apiRevision: request.revision,
                    instanceCount: 0,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }

            let imageArea = Double(image.width * image.height)
            let normalizedBox = detectorBox.normalized
            let left = max(0, Int(floor(Double(normalizedBox.x1) * Double(image.width))))
            let top = max(0, Int(floor(Double(normalizedBox.y1) * Double(image.height))))
            let right = min(image.width, Int(ceil(Double(normalizedBox.x2) * Double(image.width))))
            let bottom = min(image.height, Int(ceil(Double(normalizedBox.y2) * Double(image.height))))
            let boxArea = Double(max(right - left, 0) * max(bottom - top, 0))
            guard boxArea > 0, imageArea > 0 else {
                return VisionForegroundInstanceEvidence(
                    status: "INVALID_DETECTOR_BOX",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }

            let imageContext = CIContext()
            var selected: (index: Int, buffer: CVPixelBuffer, overlapIoU: Double)?
            var nonzeroPixelMaskCount = 0
            do {
                for instanceIndex in instances {
                    try Task.checkCancellation()
                    let maskBuffer = try observation.generateScaledMaskForImage(
                        forInstances: IndexSet(integer: instanceIndex),
                        from: requestHandler
                    )
                    let maskImage = CIImage(cvPixelBuffer: maskBuffer)
                    guard let maskCGImage = imageContext.createCGImage(maskImage, from: maskImage.extent),
                          let statistics = maskStatistics(maskCGImage, detectorBox: detectorBox)
                    else { continue }
                    guard statistics.foregroundPixelCount > 0 else { continue }
                    nonzeroPixelMaskCount += 1
                    let insideBox = statistics.boxForegroundCoverage * boxArea
                    let foregroundArea = statistics.foregroundAreaRatio * imageArea
                    let union = boxArea + foregroundArea - insideBox
                    let overlapIoU = union > 0 ? insideBox / union : 0
                    if selected == nil || overlapIoU > selected!.overlapIoU {
                        selected = (instanceIndex, maskBuffer, overlapIoU)
                    }
                }
            } catch {
                if Task.isCancelled {
                    return .cancelled
                }
                return VisionForegroundInstanceEvidence(
                    status: "INSTANCE_MASK_GENERATION_FAILED",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: VisionErrorDetails(error: error),
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: RecognitionTimepoint.now,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }
            guard let selected else {
                return VisionForegroundInstanceEvidence(
                    status: nonzeroPixelMaskCount == 0 ? "NO_NONZERO_MASK_PIXELS" : "NO_INSTANCE_OVERLAPS_DETECTOR_BBOX",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: nil,
                    artifact: nil,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: RecognitionTimepoint.now,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }
            guard selected.overlapIoU > 0 else {
                return VisionForegroundInstanceEvidence(
                    status: "NO_INSTANCE_OVERLAPS_DETECTOR_BBOX",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: nil,
                    detectorBoxOverlapIoU: selected.overlapIoU,
                    artifact: nil,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: nil,
                    artifactEndedAt: nil
                )
            }

            let artifactStartedAt = RecognitionTimepoint.now
            do {
                try Task.checkCancellation()
                let artifact = try writeMaskArtifacts(
                    maskPixelBuffer: selected.buffer,
                    originalImage: image,
                    detectorBox: detectorBox,
                    artifactPrefix: "foreground-instance",
                    directory: directory
                )
                if Task.isCancelled {
                    for path in [artifact.rawMaskFile, artifact.restoredMaskFile, artifact.overlayFile] {
                        try? FileManager.default.removeItem(at: directory.appendingPathComponent(path))
                    }
                    return .cancelled
                }
                return VisionForegroundInstanceEvidence(
                    status: "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: selected.index,
                    detectorBoxOverlapIoU: selected.overlapIoU,
                    artifact: artifact,
                    error: nil,
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: artifactStartedAt,
                    artifactEndedAt: RecognitionTimepoint.now
                )
            } catch {
                removeForegroundInstanceArtifacts(in: directory)
                if Task.isCancelled {
                    return .cancelled
                }
                return VisionForegroundInstanceEvidence(
                    status: "MASK_ARTIFACT_FAILED",
                    apiRevision: request.revision,
                    instanceCount: instances.count,
                    selectedInstanceIndex: selected.index,
                    detectorBoxOverlapIoU: selected.overlapIoU,
                    artifact: nil,
                    error: VisionErrorDetails(error: error),
                    requestStartedAt: requestStartedAt,
                    requestEndedAt: requestEndedAt,
                    artifactStartedAt: artifactStartedAt,
                    artifactEndedAt: RecognitionTimepoint.now
                )
            }
        }
        _ = Task.detached(priority: .utility) {
            let evidence = await requestTask.value
            await gate.finish()
            _ = continuation.yield(.completed(evidence))
        }
        let timeoutTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(
                    nanoseconds: UInt64(foregroundInstanceRequestMaxMilliseconds) * 1_000_000
                )
            } catch {
                return
            }
            _ = continuation.yield(.timedOut)
        }
        let outcomeTask = Task {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next() ?? .cancelled
        }
        let outcome = await withTaskCancellationHandler {
            await outcomeTask.value
        } onCancel: {
            _ = continuation.yield(.cancelled)
            requestTask.cancel()
            timeoutTask.cancel()
            removeForegroundInstanceArtifacts(in: directory)
            outcomeTask.cancel()
        }
        timeoutTask.cancel()
        outcomeTask.cancel()
        continuation.finish()
        if Task.isCancelled { return .cancelled }
        switch outcome {
        case .completed(let evidence): return evidence
        case .cancelled: return .cancelled
        case .timedOut:
            requestTask.cancel()
            removeForegroundInstanceArtifacts(in: directory)
            return .timedOut(
                startedAt: requestStartedAt,
                endedAt: RecognitionTimepoint.now
            )
        }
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

    private static func assetStatusRecord(
        phase: String,
        snapshot: VisionSeedBoxPOC.AssetStatusSnapshot,
        startedAt: RecognitionTimepoint,
        queryStarted: Bool? = nil
    ) -> [String: Any] {
        let didStartQuery = queryStarted ?? snapshot.queryStarted
        return [
            "phase": phase,
            "status": snapshot.status.rawValue,
            "query_outcome": snapshot.queryState.rawValue,
            "query_started": didStartQuery,
            "query_duration_ms": didStartQuery
                ? snapshot.queryDurationMilliseconds as Any? ?? NSNull()
                : NSNull(),
            "elapsed_ms": startedAt.durationMilliseconds(until: .now),
            "error": snapshot.error?.dictionary as Any? ?? NSNull(),
        ]
    }

    private static func timingStatus(
        for snapshot: VisionSeedBoxPOC.AssetStatusSnapshot
    ) -> RecognitionTimingStatus {
        switch snapshot.queryState {
        case .returned:
            .success
        case .timedOut:
            .failure
        case .cancelled:
            .cancelled
        }
    }

    private static func timingFailureReason(
        for snapshot: VisionSeedBoxPOC.AssetStatusSnapshot
    ) -> RecognitionFailureReason? {
        switch snapshot.queryState {
        case .returned:
            nil
        case .timedOut:
            .runtimeUnavailable
        case .cancelled:
            .userCancelled
        }
    }

    private static func remainingNanoseconds(until deadline: TimeInterval) -> UInt64 {
        UInt64(max(0, deadline - ProcessInfo.processInfo.systemUptime) * 1_000_000_000)
    }

    private static func queryAssetStatus(
        seedBox: NormalizedRect,
        deadlineUptimeSeconds: TimeInterval
    ) async -> AssetStatusQueryResult {
        guard !Task.isCancelled else { return .cancelled(durationMilliseconds: 0, queryStarted: false) }

        let gate = VisionAssetStatusQueryGate.shared
        guard await gate.begin() else {
            return .timedOut(durationMilliseconds: 0, queryStarted: false)
        }
        guard !Task.isCancelled else {
            await gate.finish()
            return .cancelled(durationMilliseconds: 0, queryStarted: false)
        }
        let startedAt = ProcessInfo.processInfo.systemUptime
        let queryDeadline = min(
            deadlineUptimeSeconds,
            startedAt + Double(assetStatusQueryMaxMilliseconds) / 1_000
        )
        let timeoutNanoseconds = UInt64(max(0, queryDeadline - startedAt) * 1_000_000_000)
        guard timeoutNanoseconds > 0 else {
            await gate.finish()
            return .timedOut(durationMilliseconds: 0, queryStarted: false)
        }

        let (stream, continuation) = AsyncStream<AssetStatusQueryResult>.makeStream(
            bufferingPolicy: .bufferingNewest(2)
        )
        let statusTask = Task.detached(priority: .utility) {
            let snapshot = await VisionSeedBoxPOC.assetStatus(seedBox: seedBox)
            let completedAt = ProcessInfo.processInfo.systemUptime
            await gate.finish()
            _ = continuation.yield(.snapshot(snapshot, completedAtUptimeSeconds: completedAt))
        }
        let timeoutTask = Task.detached(priority: .utility) {
            do {
                try await Task.sleep(nanoseconds: timeoutNanoseconds)
            } catch {
                return
            }
            _ = continuation.yield(.timedOut(
                durationMilliseconds: elapsedMilliseconds(since: startedAt),
                queryStarted: true
            ))
        }
        let outcomeTask = Task {
            var iterator = stream.makeAsyncIterator()
            return await iterator.next() ?? .cancelled(durationMilliseconds: 0, queryStarted: false)
        }
        let outcome = await withTaskCancellationHandler {
            await outcomeTask.value
        } onCancel: {
            _ = continuation.yield(.cancelled(
                durationMilliseconds: elapsedMilliseconds(since: startedAt),
                queryStarted: true
            ))
            statusTask.cancel()
            timeoutTask.cancel()
            outcomeTask.cancel()
        }
        statusTask.cancel()
        timeoutTask.cancel()
        outcomeTask.cancel()
        continuation.finish()
        if Task.isCancelled {
            return .cancelled(durationMilliseconds: elapsedMilliseconds(since: startedAt), queryStarted: true)
        }
        switch outcome {
        case .snapshot(let snapshot, completedAtUptimeSeconds: let completedAt):
            let duration = max(0, completedAt - startedAt) * 1_000
            guard completedAt < queryDeadline else {
                return .timedOut(durationMilliseconds: duration, queryStarted: true)
            }
            let completedSnapshot = VisionSeedBoxPOC.AssetStatusSnapshot(
                status: snapshot.status,
                error: snapshot.error,
                queryState: .returned,
                queryDurationMilliseconds: duration,
                queryStarted: true
            )
            return .snapshot(completedSnapshot, completedAtUptimeSeconds: completedAt)
        case .timedOut(durationMilliseconds: _, queryStarted: let queryStarted):
            return .timedOut(durationMilliseconds: elapsedMilliseconds(since: startedAt), queryStarted: queryStarted)
        case .cancelled(durationMilliseconds: _, queryStarted: let queryStarted):
            return .cancelled(durationMilliseconds: elapsedMilliseconds(since: startedAt), queryStarted: queryStarted)
        }
    }

    private static func assetStatusSnapshot(from result: AssetStatusQueryResult) -> VisionSeedBoxPOC.AssetStatusSnapshot {
        switch result {
        case .snapshot(let snapshot, _):
            return snapshot
        case .timedOut(durationMilliseconds: let duration, queryStarted: let queryStarted):
            let error = NSError(
                domain: "Yujian.VisionAssetStatusQuery",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Vision asset status query exceeded its monotonic deadline or an earlier query is still unresolved."]
            )
            return VisionSeedBoxPOC.AssetStatusSnapshot(
                status: .unknown,
                error: VisionErrorDetails(error: error),
                queryState: .timedOut,
                queryDurationMilliseconds: duration,
                queryStarted: queryStarted
            )
        case .cancelled(durationMilliseconds: let duration, queryStarted: let queryStarted):
            return VisionSeedBoxPOC.AssetStatusSnapshot(
                status: .unknown,
                error: nil,
                queryState: .cancelled,
                queryDurationMilliseconds: duration,
                queryStarted: queryStarted
            )
        }
    }

    private static func elapsedMilliseconds(since startedAt: TimeInterval) -> Double {
        max(0, ProcessInfo.processInfo.systemUptime - startedAt) * 1_000
    }

    private static func recordSkippedQuality(
        context: RecognitionTimingContext,
        quality: VisionSeedBoxQuality,
        reason: RecognitionFailureReason,
        startedAt: RecognitionTimepoint
    ) async {
        let modelVersion = "APPLE_VISION_SEEDBOX_POC_\(quality.rawValue.uppercased())"
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: modelVersion,
            stage: .visionQualityLevel,
            startedAt: startedAt,
            endedAt: startedAt,
            status: .skipped,
            failureReason: reason
        )
        await RecognitionDiagnostics.recordSkipped(context: context, modelVersion: modelVersion, stage: .visionSegmentation, reason: reason)
        await RecognitionDiagnostics.recordSkipped(context: context, modelVersion: modelVersion, stage: .maskOutputReady, reason: reason)
    }

    private static func removeForegroundInstanceArtifacts(in directory: URL) {
        guard let paths = try? FileManager.default.contentsOfDirectory(atPath: directory.path) else { return }
        for path in paths where path.contains("foreground-instance") {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(path))
        }
    }

    private static func removeMaskArtifacts(prefix: String, in directory: URL) {
        for name in ["raw-mask-\(prefix).png", "restored-mask-\(prefix).png", "overlay-\(prefix).png"] {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private static func hardwareModel() -> String {
        var size = 0
        guard sysctlbyname("hw.machine", nil, &size, nil, 0) == 0, size > 0 else {
            return "UNKNOWN"
        }
        var machine = [CChar](repeating: 0, count: size)
        guard sysctlbyname("hw.machine", &machine, &size, nil, 0) == 0 else {
            return "UNKNOWN"
        }
        return String(cString: machine)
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
        artifactPrefix: String,
        directory: URL
    ) throws -> VisionSeedBoxMaskArtifact {
        try Task.checkCancellation()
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
        try Task.checkCancellation()

        let rawName = "raw-mask-\(artifactPrefix).png"
        let restoredName = "restored-mask-\(artifactPrefix).png"
        let overlayName = "overlay-\(artifactPrefix).png"
        let stats = maskStatistics(
            restoredCGImage,
            detectorBox: detectorBox
        )
        guard let stats else { throw VisionSeedBoxPOCImageError.unableToRenderMask }
        guard stats.foregroundPixelCount > 0 else { throw VisionSeedBoxPOCImageError.emptyForegroundMask }

        try Task.checkCancellation()
        try writePNG(rawCGImage, to: directory.appendingPathComponent(rawName))
        try Task.checkCancellation()
        try writePNG(restoredCGImage, to: directory.appendingPathComponent(restoredName))
        try Task.checkCancellation()
        try writePNG(overlayCGImage, to: directory.appendingPathComponent(overlayName))
        try Task.checkCancellation()
        return VisionSeedBoxMaskArtifact(
            rawWidth: rawWidth,
            rawHeight: rawHeight,
            restoredWidth: originalImage.width,
            restoredHeight: originalImage.height,
            pixelFormat: String(format: "0x%08x", CVPixelBufferGetPixelFormatType(maskPixelBuffer)),
            foregroundPixelCount: stats.foregroundPixelCount,
            foregroundAreaRatio: stats.foregroundAreaRatio,
            foregroundWithinBoxShare: stats.foregroundWithinBoxShare,
            boxForegroundCoverage: stats.boxForegroundCoverage,
            outsideBoxForegroundRatio: stats.outsideBoxForegroundRatio,
            rawMaskFile: rawName,
            restoredMaskFile: restoredName,
            overlayFile: overlayName
        )
    }

    private static func writeMaskArtifacts(
        from readOnlyPixelBuffer: CVReadOnlyPixelBuffer,
        originalImage: CGImage,
        detectorBox: NormalizedFishBox,
        artifactPrefix: String,
        directory: URL
    ) throws -> VisionSeedBoxMaskArtifact {
        try readOnlyPixelBuffer.withUnsafeBuffer { pixelBuffer in
            try writeMaskArtifacts(
                maskPixelBuffer: pixelBuffer,
                originalImage: originalImage,
                detectorBox: detectorBox,
                artifactPrefix: artifactPrefix,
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
            foregroundPixelCount: foreground,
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
        assetStatusAfterWait: String = "NOT_CHECKED",
        assetReadyWaitOutcome: String = "NOT_RUN",
        assetStatusAfter: String? = nil,
        assetReadyWaitDurationMilliseconds: Double = 0,
        assetStatusTimeline: [[String: Any]] = [],
        visionFailures: [[String: Any]] = [],
        foregroundInstanceMask: [String: Any] = [:],
        apiRevision: String? = nil,
        inputImageWidth: Int?,
        inputImageHeight: Int?,
        modes: [VisionSeedBoxModeEvidence]
    ) -> [String: Any] {
        let foregroundRequestCount = foregroundInstanceMask["request_started"] as? Bool == true ? 1 : 0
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
        if foregroundInstanceMask["status"] as? String == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" {
            reportStatus = "FOREGROUND_INSTANCE_MASK_RETURNED"
        } else if modes.contains(where: { $0.status == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY" }) {
            reportStatus = "SEEDBOX_RUNTIME_MASKS_RETURNED"
        } else if assetReadyWaitOutcome == "WAIT_CANCELLED"
            || assetStatusTimeline.contains(where: { $0["query_outcome"] as? String == "CANCELLED" })
            || foregroundInstanceMask["status"] as? String == "CANCELLED" {
            reportStatus = "SEEDBOX_CANCELLED"
        } else if assetDownloadStatus == "DOWNLOAD_FAILED" {
            reportStatus = "SEEDBOX_ASSET_DOWNLOAD_FAILED"
        } else if modes.isEmpty {
            reportStatus = "SEEDBOX_RUNTIME_NOT_RUN"
        } else if assetStatusAfterWait != "ready" && modes.contains(where: {
            $0.status != "ASSET_DOWNLOAD_FAILED" && !$0.status.hasPrefix("SKIPPED_")
        }) {
            reportStatus = "SEEDBOX_ASSET_NOT_READY_ONE_PROBE_FAILED"
        } else if assetStatusAfterWait != "ready" {
            reportStatus = "SEEDBOX_ASSET_NOT_READY"
        } else {
            reportStatus = "FAST_REQUEST_RAN_NO_MASK_CONFIRMED"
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
                "operating_system": ProcessInfo.processInfo.operatingSystemVersionString,
                "hardware_model": hardwareModel()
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
            "vision_asset_status_after_ready_wait": assetStatusAfterWait,
            "vision_asset_ready_wait_outcome": assetReadyWaitOutcome,
            "vision_asset_status_after": assetStatusAfter as Any? ?? NSNull(),
            "vision_asset_ready_wait_duration_ms": assetReadyWaitDurationMilliseconds,
            "vision_asset_ready_wait_max_ms": assetReadyWaitMaxMilliseconds,
            "vision_asset_status_query_max_ms": assetStatusQueryMaxMilliseconds,
            "vision_asset_ready_wait_clock": "ProcessInfo.systemUptime",
            "vision_asset_status_queries_allow_overlap": false,
            "seedbox_quality_policy": "ONE_FAST_REQUEST",
            "foreground_instance_request_count": foregroundRequestCount,
            "foreground_instance_request_max_ms": foregroundInstanceRequestMaxMilliseconds,
            "vision_asset_status_timeline": assetStatusTimeline,
            "vision_failures": visionFailures,
            "vision_api_revision": apiRevision as Any? ?? NSNull(),
            "input_image_format": [
                "pixel_format": "RGB8",
                "orientation": "up_after_exif_normalization",
                "width": inputImageWidth as Any? ?? NSNull(),
                "height": inputImageHeight as Any? ?? NSNull()
            ],
            "foreground_instance_mask": foregroundInstanceMask,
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

@available(iOS 27.0, *)
private enum AssetStatusQueryResult: Sendable {
    case snapshot(VisionSeedBoxPOC.AssetStatusSnapshot, completedAtUptimeSeconds: TimeInterval)
    case timedOut(durationMilliseconds: Double, queryStarted: Bool)
    case cancelled(durationMilliseconds: Double, queryStarted: Bool)
}

private actor VisionAssetStatusQueryGate {
    static let shared = VisionAssetStatusQueryGate()

    private var hasUnresolvedQuery = false

    func begin() -> Bool {
        guard !hasUnresolvedQuery else { return false }
        hasUnresolvedQuery = true
        return true
    }

    func finish() {
        hasUnresolvedQuery = false
    }
}

private enum ForegroundInstanceQueryResult: Sendable {
    case completed(VisionForegroundInstanceEvidence)
    case cancelled
    case timedOut
}

private actor ForegroundVisionRequestGate {
    static let shared = ForegroundVisionRequestGate()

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

private struct VisionSeedBoxMaskArtifact: Sendable {
    let rawWidth: Int
    let rawHeight: Int
    let restoredWidth: Int
    let restoredHeight: Int
    let pixelFormat: String
    let foregroundPixelCount: Int
    let foregroundAreaRatio: Double?
    let foregroundWithinBoxShare: Double?
    let boxForegroundCoverage: Double?
    let outsideBoxForegroundRatio: Double?
    let rawMaskFile: String
    let restoredMaskFile: String
    let overlayFile: String
}

private struct VisionSeedBoxMaskStatistics {
    let foregroundPixelCount: Int
    let foregroundAreaRatio: Double
    let foregroundWithinBoxShare: Double
    let boxForegroundCoverage: Double
    let outsideBoxForegroundRatio: Double
}

private struct VisionForegroundInstanceEvidence: Sendable {
    let status: String
    let apiRevision: Int
    let instanceCount: Int
    let selectedInstanceIndex: Int?
    let detectorBoxOverlapIoU: Double?
    let artifact: VisionSeedBoxMaskArtifact?
    let error: VisionErrorDetails?
    let requestStartedAt: RecognitionTimepoint?
    let requestEndedAt: RecognitionTimepoint?
    let artifactStartedAt: RecognitionTimepoint?
    let artifactEndedAt: RecognitionTimepoint?

    static var cancelled: Self {
        Self(
            status: "CANCELLED",
            apiRevision: VNGenerateForegroundInstanceMaskRequestRevision1,
            instanceCount: 0,
            selectedInstanceIndex: nil,
            detectorBoxOverlapIoU: nil,
            artifact: nil,
            error: nil,
            requestStartedAt: nil,
            requestEndedAt: nil,
            artifactStartedAt: nil,
            artifactEndedAt: nil
        )
    }

    static func timedOut(startedAt: RecognitionTimepoint, endedAt: RecognitionTimepoint) -> Self {
        let error = NSError(
            domain: "Yujian.VisionForegroundInstance",
            code: 3,
            userInfo: [NSLocalizedDescriptionKey: "The single foreground instance mask request exceeded its monotonic deadline."]
        )
        return Self(
            status: "REQUEST_TIMEOUT",
            apiRevision: VNGenerateForegroundInstanceMaskRequestRevision1,
            instanceCount: 0,
            selectedInstanceIndex: nil,
            detectorBoxOverlapIoU: nil,
            artifact: nil,
            error: VisionErrorDetails(error: error),
            requestStartedAt: startedAt,
            requestEndedAt: endedAt,
            artifactStartedAt: nil,
            artifactEndedAt: nil
        )
    }

    static var unresolvedPriorRequest: Self {
        let error = NSError(
            domain: "Yujian.VisionForegroundInstance",
            code: 2,
            userInfo: [NSLocalizedDescriptionKey: "A prior synchronous Vision foreground request has not returned."]
        )
        return Self(
            status: "PRIOR_REQUEST_UNRESOLVED",
            apiRevision: VNGenerateForegroundInstanceMaskRequestRevision1,
            instanceCount: 0,
            selectedInstanceIndex: nil,
            detectorBoxOverlapIoU: nil,
            artifact: nil,
            error: VisionErrorDetails(error: error),
            requestStartedAt: nil,
            requestEndedAt: nil,
            artifactStartedAt: nil,
            artifactEndedAt: nil
        )
    }

    var dictionary: [String: Any] {
        let allStagesEndedAt = artifactEndedAt ?? requestEndedAt
        var payload: [String: Any] = [
            "provider_id": "VNGenerateForegroundInstanceMaskRequest",
            "api_revision": apiRevision,
            "quality_level": "VISION_DEFAULT",
            "status": status,
            "instance_count": instanceCount,
            "request_started": requestStartedAt != nil,
            "selected_instance_index": selectedInstanceIndex as Any? ?? NSNull(),
            "detector_bbox_overlap_iou": detectorBoxOverlapIoU as Any? ?? NSNull(),
            "request_duration_ms": duration(from: requestStartedAt, until: requestEndedAt) as Any? ?? NSNull(),
            "artifact_duration_ms": duration(from: artifactStartedAt, until: artifactEndedAt) as Any? ?? NSNull(),
            "total_duration_ms": duration(from: requestStartedAt, until: allStagesEndedAt) as Any? ?? NSNull(),
            "orientation": "up_after_exif_normalization",
            "production_mask_admitted": false,
            "failure": error?.dictionary as Any? ?? NSNull()
        ]
        if let artifact {
            payload.merge([
                "mask_width": artifact.rawWidth,
                "mask_height": artifact.rawHeight,
                "restored_width": artifact.restoredWidth,
                "restored_height": artifact.restoredHeight,
                "pixel_format": artifact.pixelFormat,
                "foreground_pixel_count": artifact.foregroundPixelCount,
                "foreground_area_ratio": artifact.foregroundAreaRatio as Any? ?? NSNull(),
                "foreground_within_detector_box_share": artifact.foregroundWithinBoxShare as Any? ?? NSNull(),
                "detector_box_foreground_coverage": artifact.boxForegroundCoverage as Any? ?? NSNull(),
                "outside_box_foreground_ratio": artifact.outsideBoxForegroundRatio as Any? ?? NSNull(),
                "raw_mask_file": artifact.rawMaskFile,
                "restored_mask_file": artifact.restoredMaskFile,
                "overlay_file": artifact.overlayFile
            ]) { _, new in new }
        }
        return payload
    }

    private func duration(from start: RecognitionTimepoint?, until end: RecognitionTimepoint?) -> Double? {
        guard let start, let end else { return nil }
        return start.durationMilliseconds(until: end)
    }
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
    let foregroundPixelCount: Int?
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
            foregroundPixelCount: nil,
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
            foregroundPixelCount: nil,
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

    static func assetNotReady(
        quality: VisionSeedBoxQuality,
        apiRevision: String,
        status: String
    ) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "SKIPPED_ASSET_NOT_READY",
            apiRevision: apiRevision,
            durationMilliseconds: 0,
            maskWidth: nil,
            maskHeight: nil,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: nil,
            foregroundPixelCount: nil,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: "ASSET_STATUS_\(status.uppercased())"
        )
    }

    static func skippedSingleFastPolicy(quality: VisionSeedBoxQuality, apiRevision: String) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "SKIPPED_SINGLE_FAST_POLICY",
            apiRevision: apiRevision,
            durationMilliseconds: 0,
            maskWidth: nil,
            maskHeight: nil,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: nil,
            foregroundPixelCount: nil,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: "SINGLE_FAST_REQUEST_POLICY"
        )
    }

    static func cancelled(quality: VisionSeedBoxQuality, apiRevision: String) -> Self {
        Self(
            qualityLevel: quality.rawValue,
            status: "SKIPPED_CANCELLED",
            apiRevision: apiRevision,
            durationMilliseconds: 0,
            maskWidth: nil,
            maskHeight: nil,
            restoredWidth: nil,
            restoredHeight: nil,
            pixelFormat: nil,
            foregroundPixelCount: nil,
            foregroundAreaRatio: nil,
            foregroundWithinDetectorBoxShare: nil,
            detectorBoxForegroundCoverage: nil,
            outsideBoxForegroundRatio: nil,
            rawMaskFile: nil,
            restoredMaskFile: nil,
            overlayFile: nil,
            failureCode: "USER_CANCELLED"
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
            foregroundPixelCount: evidence.foregroundPixelCount,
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
            foregroundPixelCount: nil,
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
            "foreground_pixel_count": foregroundPixelCount as Any? ?? NSNull(),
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
    case emptyForegroundMask
    case unableToWritePNG
}
#endif
