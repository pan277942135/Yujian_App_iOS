import CryptoKit
import Foundation
import SwiftUI
import UniformTypeIdentifiers
import UIKit
import YujianDomain

struct RecognitionEvidenceDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

enum RecognitionEvidenceExporter {
    static func persistConfirmedRecognitionEvidence(
        context: RecognitionTimingContext,
        result: NativeRecognitionResult
    ) async throws -> URL {
        guard RecognitionDiagnostics.catchReadbackJSON(for: context) != nil else {
            throw EvidenceDataError.timingUnavailable
        }
        let export = try await build(context: context, result: result, failureCode: nil)
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let evidenceDirectory = documentsURL
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("Confirmed", isDirectory: true)
        try FileManager.default.createDirectory(
            at: evidenceDirectory,
            withIntermediateDirectories: true
        )
        let destination = evidenceDirectory.appendingPathComponent(export.filename)
        try export.document.data.write(to: destination, options: .atomic)
        return destination
    }

    static func confirmedEvidenceURL(attemptID: String) -> URL? {
        guard let uuid = UUID(uuidString: attemptID) else { return nil }
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documentsURL
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("Confirmed", isDirectory: true)
            .appendingPathComponent("recognition-evidence-\(uuid.uuidString.prefix(8).lowercased()).zip")
    }

    static func build(
        context: RecognitionTimingContext,
        result: NativeRecognitionResult?,
        failureCode: String?
    ) async throws -> (document: RecognitionEvidenceDocument, filename: String) {
        let timing = try await RecognitionDiagnostics.timingJSONLines(for: context)
        let memory = await RecognitionDiagnostics.memoryJSONLines(for: context)
        let detector = try json(detectorSummary(for: result))
        let classifier = try json(classifierSummary(for: result))
        let bbox = try json(bboxContract(for: result))
        let vision = visionDiagnosticEvidence(for: context)
        let mask = try json(maskSummary(visionReport: vision.report))
        let catchReadback = RecognitionDiagnostics.catchReadbackJSON(for: context)
        let resultData = try json(resultSummary(
            context: context,
            result: result,
            failureCode: failureCode,
            catchReadback: catchReadback
        ))
        let failureValue: Any = failureCode.map { $0 as Any } ?? NSNull()
        let failureData = try json([
            "attempt_id": context.attemptID.uuidString.lowercased(),
            "status": failureCode == nil ? "NO_PIPELINE_FAILURE_RECORDED" : "FAILED_OR_CANCELLED",
            "failure_code": failureValue,
            "raw_error_text_included": false
        ])
        let build = try json(buildIdentity(context: context))
        let deviceIdentity = await MainActor.run {
            (systemVersion: UIDevice.current.systemVersion, model: UIDevice.current.model)
        }
        let environment = try json(environmentIdentity(
            systemVersion: deviceIdentity.systemVersion,
            deviceFamily: deviceIdentity.model
        ))
        let model = try json(modelIdentity(context: context, result: result))

        let payloads: [(String, Data)] = [
            ("build_identity.json", build),
            ("environment.json", environment),
            ("model_identity.json", model),
            ("recognition_timing.jsonl", timing),
            ("detector_summary.json", detector),
            ("classifier_summary.json", classifier),
            ("bbox_contract.json", bbox),
            ("mask_summary.json", mask),
            ("vision_seedbox_diagnostics.json", vision.data),
            ("result_summary.json", resultData),
            ("memory_samples.jsonl", memory),
            ("failures.json", failureData)
        ]
        let manifest = try json([
            "schema_version": 1,
            "created_at": ISO8601DateFormatter().string(from: .now),
            "session_id": context.sessionID.uuidString.lowercased(),
            "attempt_id": context.attemptID.uuidString.lowercased(),
            "image_id": context.imageID,
            "photo_sha256": context.photoSHA256,
            "source_sha": optionalJSONValue(context.sourceSHA),
            "privacy": [
                "original_photo_included": false,
                "photo_tensor_included": false,
                "vision_mask_images_included": false,
                "location_text_included": false,
                "story_text_included": false,
                "credentials_included": false
            ],
            "files": payloads.map { payload in
                let (path, data) = payload
                return [
                    "path": path,
                    "size_bytes": data.count,
                    "sha256": sha256(data)
                ] as [String: Any]
            }
        ])
        let files = [RecognitionEvidenceFile(path: "manifest.json", contents: manifest)]
            + payloads.map { RecognitionEvidenceFile(path: $0.0, contents: $0.1) }
        let archiveData = try RecognitionEvidenceArchive.make(files: files)
        return (
            RecognitionEvidenceDocument(data: archiveData),
            "recognition-evidence-\(context.attemptID.uuidString.prefix(8).lowercased()).zip"
        )
    }

    private static func detectorSummary(for result: NativeRecognitionResult?) -> [String: Any] {
        guard let result else {
            return ["status": "NOT_RUN", "reason": "Recognition produced no detector result."]
        }
        let evidence = result.detectorEvidence
        return [
            "status": "EXECUTED",
            "model_id": result.detectorModelVersion,
            "model_sha256": result.detectorModelSHA256,
            "input_tensor_sha256": evidence.inputTensorSHA256,
            "input_tensor_shape": evidence.inputTensorShape,
            "output_tensor_sha256": evidence.outputTensorSHA256,
            "output_tensor_shape": evidence.outputTensorShape,
            "selected_orientation": evidence.selectedOrientation,
            "raw_output_values": evidence.outputValues.map(jsonNumber),
            "detections": evidence.detections.map { detection in
                [
                    "class_name": detection.className,
                    "confidence": jsonNumber(detection.confidence),
                    "bbox_xyxy_normalized_top_left": [
                        jsonNumber(detection.box.x1),
                        jsonNumber(detection.box.y1),
                        jsonNumber(detection.box.x2),
                        jsonNumber(detection.box.y2)
                    ]
                ] as [String: Any]
            }
        ]
    }

    private static func classifierSummary(for result: NativeRecognitionResult?) -> [String: Any] {
        guard let result, let evidence = result.classifierEvidence else {
            return [
                "status": "NOT_RUN",
                "reason": result.map { "quality_gate_\($0.assessment.status.rawValue)" } ?? "no_detector_result"
            ]
        }
        return [
            "status": "EXECUTED",
            "model_id": result.classifierModelVersion,
            "model_sha256": result.classifierModelSHA256,
            "runtime": "TensorFlowLiteSwift 2.17.0",
            "input_tensor_sha256": evidence.inputTensorSHA256,
            "input_tensor_shape": evidence.inputTensorShape,
            "output_tensor_sha256": evidence.outputTensorSHA256,
            "output_tensor_shape": evidence.outputTensorShape,
            "output_logits": evidence.logits.map(jsonNumber),
            "predictions_top_k": result.predictions.enumerated().map { item in
                let (rank, prediction) = item
                return [
                    "rank": rank + 1,
                    "class_index": prediction.classIndex,
                    "species_key": prediction.speciesKey,
                    "common_name_zh": prediction.commonNameZh,
                    "confidence": jsonNumber(prediction.confidence)
                ] as [String: Any]
            }
        ]
    }

    private static func bboxContract(for result: NativeRecognitionResult?) -> [String: Any] {
        let limits: [String: Any] = [
            "strong_confidence_min": jsonNumber(FishDetectionQualityGate.strongConfidence),
            "weak_confidence_min": jsonNumber(FishDetectionQualityGate.weakConfidence),
            "minimum_area_ratio": jsonNumber(FishDetectionQualityGate.minimumPrimaryAreaRatio),
            "edge_margin_ratio": jsonNumber(FishDetectionQualityGate.incompleteEdgeMarginRatio),
            "crop_expand_ratio": jsonNumber(FishDetectionQualityGate.cropExpandRatio),
            "one_strong_fish_required": true
        ]
        guard let result else {
            return ["status": "NOT_RUN", "limits": limits]
        }
        let assessment = result.assessment
        let primaryBox: Any = assessment.primary.map { box($0.box) as Any } ?? NSNull()
        let classifierCropBox: Any = assessment.cropBox.map { box($0) as Any } ?? NSNull()
        return [
            "status": assessment.status.rawValue,
            "reason_code": assessment.reason,
            "limits": limits,
            "strong_detection_count": assessment.strongDetections.count,
            "weak_detection_count": assessment.weakDetections.count,
            "classifier_eligible": assessment.isClassifierEligible,
            "primary_bbox_xyxy_normalized_top_left": primaryBox,
            "classifier_crop_bbox_xyxy_normalized_top_left": classifierCropBox
        ]
    }

    private static func visionDiagnosticEvidence(
        for context: RecognitionTimingContext
    ) -> (report: [String: Any], data: Data) {
        let documentsURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let reportURL = documentsURL
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionSeedBoxPOC", isDirectory: true)
            .appendingPathComponent(context.attemptID.uuidString.lowercased(), isDirectory: true)
            .appendingPathComponent("vision-seedbox-poc.json")

        if let data = try? Data(contentsOf: reportURL),
           let report = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           report["attempt_id"] as? String == context.attemptID.uuidString.lowercased(),
           report["photo_sha256"] as? String == context.photoSHA256,
           report["production_mask_admitted"] as? Bool == false {
            return (report, data)
        }

        let report: [String: Any] = [
            "schema_version": 1,
            "status": "NOT_RUN_IN_RECOGNITION_PIPELINE",
            "attempt_id": context.attemptID.uuidString.lowercased(),
            "photo_sha256": context.photoSHA256,
            "source_sha": context.sourceSHA as Any? ?? NSNull(),
            "production_mask_admitted": false,
            "quality_modes": [],
            "foreground_instance_mask": ["status": "NOT_RUN"],
            "ground_truth_quality_evaluation": "NOT_RUN_NO_REVIEWED_45_PHOTO_MASK_DATASET"
        ]
        let data = (try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        return (report, data)
    }

    private static func maskSummary(visionReport: [String: Any]) -> [String: Any] {
        let qualityModes = visionReport["quality_modes"] as? [[String: Any]] ?? []
        var modeStatuses: [String: String] = [:]
        for mode in qualityModes {
            guard let quality = mode["quality_level"] as? String,
                  let status = mode["status"] as? String
            else { continue }
            modeStatuses[quality] = status
        }
        let foregroundInstance = visionReport["foreground_instance_mask"] as? [String: Any] ?? [:]
        let hasSeedBoxMask = qualityModes.contains {
            $0["status"] as? String == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
        }
        let hasForegroundMask = foregroundInstance["status"] as? String == "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
        let maskEmitted = hasSeedBoxMask || hasForegroundMask
        return [
            "status": maskEmitted
                ? "MASK_OUTPUT_READY_DIAGNOSTIC_ONLY"
                : (visionReport["status"] as? String ?? "NOT_RUN"),
            "mask_emitted": maskEmitted,
            "bbox_used_as_mask": false,
            "production_mask_admitted": false,
            "vision_diagnostic_report_included": true,
            "vision_report_status": visionReport["status"] as? String ?? "UNKNOWN",
            "quality_modes": modeStatuses,
            "foreground_instance_mask_status": foregroundInstance["status"] as? String ?? "NOT_RUN",
            "ground_truth_quality_evaluation": visionReport["ground_truth_quality_evaluation"] as? String
                ?? "NOT_RUN_NO_REVIEWED_45_PHOTO_MASK_DATASET",
            "reason": maskEmitted
                ? "A real Vision mask was exported as QA diagnostic evidence only."
                : "Vision diagnostics did not emit a mask for this attempt."
        ]
    }

    private static func resultSummary(
        context: RecognitionTimingContext,
        result: NativeRecognitionResult?,
        failureCode: String?,
        catchReadback: Data?
    ) -> [String: Any] {
        let modelResult: Any
        if let result {
            modelResult = [
                "recognition_status": result.assessment.status.rawValue,
                "predictions": result.predictions.map { prediction in
                    [
                        "class_index": prediction.classIndex,
                        "species_key": prediction.speciesKey,
                        "common_name_zh": prediction.commonNameZh,
                        "confidence": jsonNumber(prediction.confidence)
                    ] as [String: Any]
                }
            ] as [String: Any]
        } else {
            modelResult = NSNull()
        }
        var value: [String: Any] = [
            "attempt_id": context.attemptID.uuidString.lowercased(),
            "image_id": context.imageID,
            "photo_sha256": context.photoSHA256,
            "pipeline_status": failureCode ?? (result == nil ? "NO_RESULT" : "RESULT_READY"),
            "model_result": modelResult,
            "save_status": catchReadback == nil ? "NOT_SAVED_OR_NOT_READ_BACK" : "READBACK_CONFIRMED"
        ]
        if let catchReadback,
           let summary = try? JSONSerialization.jsonObject(with: catchReadback) {
            value["saved_catch_readback"] = summary
        }
        return value
    }

    private static func buildIdentity(context: RecognitionTimingContext) -> [String: Any] {
        [
            "source_sha": optionalJSONValue(context.sourceSHA),
            "bundle_identifier": optionalJSONValue(Bundle.main.bundleIdentifier),
            "app_version": optionalJSONValue(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String),
            "build_number": optionalJSONValue(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String),
            "recognition_candidate_admission_enabled": RecognitionAdmission.isEnabled,
            "evidence_schema_version": 1
        ]
    }

    private static func environmentIdentity(
        systemVersion: String,
        deviceFamily: String
    ) -> [String: Any] {
        [
            "platform": "iOS",
            "operating_system_version": systemVersion,
            "device_family": deviceFamily,
            "process_physical_memory_bytes": ProcessInfo.processInfo.physicalMemory,
            "simulator": optionalJSONValue(ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"])
        ]
    }

    private static func modelIdentity(
        context: RecognitionTimingContext,
        result: NativeRecognitionResult?
    ) -> [String: Any] {
        [
            "detector": [
                "model_id": result?.detectorModelVersion ?? context.detectorModelVersion ?? "DET_FISH_v0.3",
                "sha256": result?.detectorModelSHA256 ?? context.detectorModelSHA256 ?? "98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1"
            ],
            "classifier": [
                "model_id": result?.classifierModelVersion ?? context.classifierModelVersion ?? "MODEL_CROP_M1_v0.2",
                "sha256": result?.classifierModelSHA256 ?? context.classifierModelSHA256 ?? "29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18"
            ],
            "runtime_version": context.runtimeVersion as Any? ?? NSNull()
        ]
    }

    private static func box(_ value: NormalizedFishBox) -> [Double] {
        [value.x1, value.y1, value.x2, value.y2].map(Double.init)
    }

    private static func optionalJSONValue<T>(_ value: T?) -> Any {
        value.map { $0 as Any } ?? NSNull()
    }

    private static func jsonNumber(_ value: Float) -> Any {
        if value.isFinite { return Double(value) }
        return NSNull()
    }

    private static func json(_ object: Any) throws -> Data {
        try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
