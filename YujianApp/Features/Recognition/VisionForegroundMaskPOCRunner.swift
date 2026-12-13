import CryptoKit
import Foundation
import YujianDomain

@available(iOS 17.0, *)
enum VisionForegroundMaskPOCRunner {
    static func run(photo: PhotoDraft, result: NativeRecognitionResult) async -> String {
        let context = result.timingContext
        let directory = evidenceDirectory(for: context.attemptID)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        guard photo.imageSHA256 == context.photoSHA256,
              let detection = result.assessment.primary,
              detection.box.isValid
        else {
            let report = baseReport(photo: photo, result: result)
            write(report: report.merging([
                "status": "SKIPPED_INVALID_RECOGNITION_OR_PHOTO_IDENTITY",
                "failure_code": "INVALID_DETECTOR_BOX_OR_PHOTO_SHA256"
            ]) { _, new in new }, to: directory)
            return "SKIPPED_INVALID_RECOGNITION_OR_PHOTO_IDENTITY"
        }

        let provider = VisionForegroundMaskProvider()
        let capabilities = await provider.prepareCapabilities()
        guard capabilities.isAvailable else {
            let report = baseReport(photo: photo, result: result).merging([
                "status": "PROVIDER_UNAVAILABLE",
                "failure_code": capabilities.reasonCode as Any? ?? NSNull()
            ]) { _, new in new }
            write(report: report, to: directory)
            return "PROVIDER_UNAVAILABLE"
        }

        let startedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.recordMemory(context: context, phase: "foreground_instance_before")
        let maskResult = await provider.extractMask(FishMaskRequest(
            photo: RecognitionPhoto(
                bytes: photo.data,
                imageID: photo.id.uuidString.lowercased(),
                imageSHA256: photo.imageSHA256
            ),
            attemptID: context.attemptID,
            detectorBox: detection.box
        ))
        let endedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
            stage: .visionSegmentation,
            startedAt: startedAt,
            endedAt: endedAt,
            status: maskResult.failureCode == nil ? .success : .failure,
            failureReason: maskResult.failureCode == nil ? nil : .runtimeUnavailable
        )
        if maskResult.artifactFileNames.contains("foreground-instance-restored-alpha-mask.png") {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
                stage: .maskRestore,
                startedAt: startedAt,
                endedAt: endedAt,
                status: .success
            )
        }
        if maskResult.canDisplayDiagnosticMask {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
                stage: .maskOutputReady,
                startedAt: startedAt,
                endedAt: endedAt
            )
        }
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "APPLE_VISION_FOREGROUND_INSTANCE_MASK",
            stage: .maskQualityGate,
            startedAt: endedAt,
            endedAt: endedAt,
            status: maskResult.canDisplayDiagnosticMask ? .success : .failure,
            failureReason: maskResult.canDisplayDiagnosticMask ? nil : .qualityGateRejected
        )
        await RecognitionDiagnostics.recordMemory(context: context, phase: "foreground_instance_after")

        var report = baseReport(photo: photo, result: result)
        report["artifact_files"] = artifactFileManifest(maskResult.artifactFileNames, attemptID: context.attemptID)
        report.merge(maskEvidence(maskResult, capabilities: capabilities)) { _, new in new }
        write(report: report, to: directory)
        return "association=\(maskResult.associationStatus.rawValue); quality=\(maskResult.qualityGateStatus.rawValue); failure=\(maskResult.failureCode ?? maskResult.qualityFailureCode ?? "NONE")"
    }

    static func displayableOverlayData(attemptID: UUID, expectedPhotoSHA256: String) -> Data? {
        let directory = evidenceDirectory(for: attemptID)
        let reportURL = directory.appendingPathComponent("vision-foreground-instance-poc.json")
        guard let data = try? Data(contentsOf: reportURL),
              let report = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (report["attempt_id"] as? String)?.lowercased() == attemptID.uuidString.lowercased(),
              report["photo_sha256"] as? String == expectedPhotoSHA256,
              report["can_display_diagnostic_mask"] as? Bool == true,
              let name = report["overlay_file"] as? String,
              name.hasPrefix("foreground-instance-"), name.hasSuffix(".png"),
              URL(fileURLWithPath: name).lastPathComponent == name
        else { return nil }
        let overlay = try? Data(contentsOf: directory.appendingPathComponent(name))
        guard let overlay, overlay.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]) else { return nil }
        return overlay
    }

    private static func baseReport(photo: PhotoDraft, result: NativeRecognitionResult) -> [String: Any] {
        let detection = result.assessment.primary
        return [
            "schema_version": 1,
            "provider_id": "VNGenerateForegroundInstanceMaskRequest",
            "status": "NOT_STARTED",
            "attempt_id": result.timingContext.attemptID.uuidString.lowercased(),
            "photo_sha256": photo.imageSHA256,
            "source_sha": result.timingContext.sourceSHA as Any? ?? NSNull(),
            "source_image_encoded_width": photo.pixelWidth as Any? ?? NSNull(),
            "source_image_encoded_height": photo.pixelHeight as Any? ?? NSNull(),
            "exif_orientation": photo.exifOrientation as Any? ?? NSNull(),
            "upright_coordinate_space": FishMaskCoordinateSpace.originalImageNormalizedTopLeft.rawValue,
            "detector_model_id": result.detectorModelVersion,
            "detector_model_sha256": result.detectorModelSHA256,
            "detector_predictions": result.detectorEvidence.detections.map { item in
                [
                    "confidence": Double(item.confidence),
                    "bbox_xyxy_normalized_top_left": [Double(item.box.x1), Double(item.box.y1), Double(item.box.x2), Double(item.box.y2)]
                ] as [String: Any]
            },
            "primary_detector_bbox_xyxy_normalized_top_left": detection.map {
                [Double($0.box.x1), Double($0.box.y1), Double($0.box.x2), Double($0.box.y2)]
            } as Any? ?? NSNull(),
            "classifier_model_id": result.classifierModelVersion,
            "classifier_model_sha256": result.classifierModelSHA256,
            "classifier_predictions": result.predictions.map { item in
                [
                    "class_index": item.classIndex,
                    "species_key": item.speciesKey,
                    "common_name_zh": item.commonNameZh,
                    "confidence": Double(item.confidence)
                ] as [String: Any]
            },
            "automatic_subject_association": "NOT_RUN_BY_VISIONKIT_INTERACTIVE_POC",
            "seedbox_route": "NOT_RUN_BY_FOREGROUND_PROVIDER",
            "ground_truth_iou_status": "NOT_RUN_NO_REVIEWED_GROUND_TRUTH",
            "manual_fish_head_tail_fins_review": "PENDING_REAL_IPHONE_USER_REVIEW",
            "production_mask_admitted": false,
            "fish_path_status": "NOT_BUILT_PRODUCTION_ADMISSION_PENDING",
            "recognition_evidence_zip_integration": "PENDING_PRODUCTION_MASK_ADMISSION"
        ]
    }

    private static func maskEvidence(
        _ result: FishMaskResult,
        capabilities: FishMaskProviderCapabilities
    ) -> [String: Any] {
        let alphaMaskFile = "foreground-instance-restored-alpha-mask.png"
        let overlayFile = "foreground-instance-overlay.png"
        return [
            "status": result.failureCode ?? (result.canDisplayDiagnosticMask ? "DIAGNOSTIC_CANDIDATE_AVAILABLE" : "CANDIDATE_REJECTED"),
            "provider_name": result.providerName,
            "provider_version": result.providerVersion,
            "provider_available": capabilities.isAvailable,
            "request_limit_ms": VisionForegroundMaskProvider.requestLimitMilliseconds,
            "request_duration_ms": result.durationMilliseconds,
            "request_count": result.requestStarted ? 1 : 0,
            "source_image_width": result.sourceImageWidth as Any? ?? NSNull(),
            "source_image_height": result.sourceImageHeight as Any? ?? NSNull(),
            "mask_width": result.maskWidth as Any? ?? NSNull(),
            "mask_height": result.maskHeight as Any? ?? NSNull(),
            "mask_coordinate_space": result.coordinateSpace.rawValue,
            "mask_orientation": result.orientation,
            "mask_pixel_count": result.maskPixelCount as Any? ?? NSNull(),
            "mask_bounds_normalized_top_left": result.maskBoundingBox.map {
                [Double($0.x1), Double($0.y1), Double($0.x2), Double($0.y2)]
            } as Any? ?? NSNull(),
            "detector_bbox_iou": result.detectorBBoxIoU as Any? ?? NSNull(),
            "detector_bbox_coverage": result.detectorBBoxCoverage as Any? ?? NSNull(),
            "foreground_inside_detector_bbox_share": result.foregroundWithinDetectorBBoxShare as Any? ?? NSNull(),
            "foreground_area_ratio": result.foregroundAreaRatio as Any? ?? NSNull(),
            "automatic_association_status": result.associationStatus.rawValue,
            "quality_gate_status": result.qualityGateStatus.rawValue,
            "quality_failure_code": result.qualityFailureCode as Any? ?? NSNull(),
            "can_display_diagnostic_mask": result.canDisplayDiagnosticMask,
            "raw_mask_file": result.artifactFileNames.first(where: { $0.contains("raw-mask") }) as Any? ?? NSNull(),
            "restored_alpha_mask_file": result.artifactFileNames.contains(alphaMaskFile) ? alphaMaskFile as Any : NSNull(),
            "overlay_file": result.artifactFileNames.contains(overlayFile) ? overlayFile as Any : NSNull(),
            "failure_code": result.failureCode as Any? ?? NSNull(),
            "production_mask_admitted": false,
            "fish_path_status": "NOT_BUILT_PRODUCTION_ADMISSION_PENDING"
        ]
    }

    private static func evidenceDirectory(for attemptID: UUID) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionForegroundInstance", isDirectory: true)
            .appendingPathComponent(attemptID.uuidString.lowercased(), isDirectory: true)
    }

    private static func artifactFileManifest(_ names: [String], attemptID: UUID) -> [[String: Any]] {
        let directory = evidenceDirectory(for: attemptID)
        return names.compactMap { name in
            guard URL(fileURLWithPath: name).lastPathComponent == name,
                  let data = try? Data(contentsOf: directory.appendingPathComponent(name)),
                  data.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
            else { return nil }
            return [
                "name": name,
                "size_bytes": data.count,
                "sha256": sha256(data)
            ]
        }
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func write(report: [String: Any], to directory: URL) {
        guard JSONSerialization.isValidJSONObject(report),
              let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        else { return }
        try? data.write(to: directory.appendingPathComponent("vision-foreground-instance-poc.json"), options: .atomic)
    }
}
