import CryptoKit
import Foundation
import TensorFlowLite
import YujianDomain
import onnxruntime_objc

enum NativeRecognitionRuntimeError: Error, LocalizedError {
    case modelAssetMissing(String)
    case modelChecksumMismatch(String)
    case invalidRuntimeSchema(String)
    case invalidTensorData

    var errorDescription: String? {
        switch self {
        case .modelAssetMissing:
            return "应用包缺少识别模型资源。请重新安装开发构建。"
        case .modelChecksumMismatch:
            return "识别模型完整性校验失败。"
        case .invalidRuntimeSchema:
            return "模型运行时接口与冻结合同不一致。"
        case .invalidTensorData:
            return "模型返回了无效张量。"
        }
    }
}

struct NativeRecognitionSpeciesPrediction: Identifiable, Sendable {
    let classIndex: Int
    let speciesKey: String
    let commonNameZh: String
    let confidence: Float

    var id: Int { classIndex }
}

struct NativeDetectorInferenceEvidence: Sendable {
    let detections: [FishDetection]
    let inputTensorSHA256: String
    let outputTensorSHA256: String
    let inputTensorShape: [Int]
    let outputTensorShape: [Int]
    let outputValues: [Float]
    let selectedOrientation: String
}

struct NativeClassifierInferenceEvidence: Sendable {
    let predictions: [SpeciesPrediction]
    let logits: [Float]
    let inputTensorSHA256: String
    let outputTensorSHA256: String
    let inputTensorShape: [Int]
    let outputTensorShape: [Int]
}

struct NativeRecognitionResult: Sendable {
    let assessment: FishDetectionAssessment
    let predictions: [NativeRecognitionSpeciesPrediction]
    let detectorEvidence: NativeDetectorInferenceEvidence
    let classifierEvidence: NativeClassifierInferenceEvidence?
    let detectorModelVersion: String
    let detectorModelSHA256: String
    let classifierModelVersion: String
    let classifierModelSHA256: String
    let timingContext: RecognitionTimingContext
    let completedAt: RecognitionTimepoint
}

/// One attempt through the native ONNX detector and TFLite classifier.
actor NativeFishRecognitionRuntime {
    private let detector: ONNXFishDetector
    private let classifier: TFLiteFishClassifier
    private let classes: [ModelSpecies]

    init(bundle: Bundle = .main) throws {
        let detectorURL = try ModelAssetLocator.verifiedURL(
            in: bundle,
            name: "fish_detector_yolox_nano_v0_1",
            extension: "onnx",
            expectedSHA256: ONNXFishDetector.modelSHA256
        )
        let classifierURL = try ModelAssetLocator.verifiedURL(
            in: bundle,
            name: "fish_classifier_v0_2",
            extension: "tflite",
            expectedSHA256: TFLiteFishClassifier.modelSHA256
        )
        detector = ONNXFishDetector(modelURL: detectorURL)
        classifier = TFLiteFishClassifier(modelURL: classifierURL)
        classes = try FishClassCatalog.load().validatedClasses()
    }

    func recognize(attempt: RecognitionAttempt) async throws -> NativeRecognitionResult {
        let timingContext = RecognitionTimingContext(
            attempt: attempt,
            detectorModelVersion: ONNXFishDetector.modelVersion,
            detectorModelSHA256: ONNXFishDetector.modelSHA256,
            classifierModelVersion: TFLiteFishClassifier.modelVersion,
            classifierModelSHA256: TFLiteFishClassifier.modelSHA256,
            runtimeVersion: "onnxruntime_objc 1.29.0; TensorFlowLiteSwift 2.17.0"
        )
        let decodeStartedAt = RecognitionTimepoint.now
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(attempt.photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: decodeStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }
        let decodeEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: "IMAGE_INGESTION",
            stage: .imageDecode,
            startedAt: decodeStartedAt,
            endedAt: decodeEndedAt
        )
        await RecognitionDiagnostics.recordSkipped(
            context: timingContext,
            modelVersion: "IMAGE_INGESTION",
            stage: .exifNormalize,
            reason: .combinedIntoImageDecode
        )
        RecognitionDiagnostics.persistTestPixelImage(
            context: timingContext,
            imageName: "canonical-rgb",
            width: image.width,
            height: image.height,
            bytes: Data(image.pixels),
            attributes: [
                "decoder": "ImageIO CGImageSource + CoreGraphics",
                "orientation": "upright_after_exif_transform",
                "color_space": "sRGB",
                "alpha_handling": "premultipliedLast_rendered_then_RGB_channels_copied",
            ]
        )

        await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "before_detector")
        let detectorStartedAt = RecognitionTimepoint.now
        let detectorEvidence = try await detector.detectWithEvidence(image: image, timingContext: timingContext)
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: ONNXFishDetector.modelVersion,
            stage: .detectorOutputReady,
            startedAt: detectorStartedAt,
            endedAt: RecognitionTimepoint.now
        )
        await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "after_detector")
        let bboxSelectionStartedAt = RecognitionTimepoint.now
        let assessment = FishDetectionQualityGate.assess(detectorEvidence.detections)
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: ONNXFishDetector.modelVersion,
            stage: .bboxSelection,
            startedAt: bboxSelectionStartedAt,
            endedAt: RecognitionTimepoint.now
        )
        guard assessment.isClassifierEligible, let cropBox = assessment.cropBox else {
            await RecognitionDiagnostics.recordSkipped(
                context: timingContext,
                modelVersion: TFLiteFishClassifier.modelVersion,
                stage: .classifierPreprocess,
                reason: .qualityGateRejected
            )
            await RecognitionDiagnostics.recordSkipped(
                context: timingContext,
                modelVersion: TFLiteFishClassifier.modelVersion,
                stage: .classifierInference,
                reason: .qualityGateRejected
            )
            await recordUnimplementedStages(context: timingContext, reason: .featureNotImplemented)
            return result(
                assessment: assessment,
                predictions: [],
                detectorEvidence: detectorEvidence,
                classifierEvidence: nil,
                timingContext: timingContext
            )
        }

        do {
            try Task.checkCancellation()
        } catch {
            await RecognitionDiagnostics.recordSkipped(
                context: timingContext,
                modelVersion: TFLiteFishClassifier.modelVersion,
                stage: .classifierPreprocess,
                reason: .userCancelled
            )
            await RecognitionDiagnostics.recordSkipped(
                context: timingContext,
                modelVersion: TFLiteFishClassifier.modelVersion,
                stage: .classifierInference,
                reason: .userCancelled
            )
            await recordUnimplementedStages(context: timingContext, reason: .userCancelled)
            throw error
        }

        await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "before_classifier")
        let classifierEvidence = try await classifier.classify(
            image: image,
            crop: cropBox,
            timingContext: timingContext
        )
        await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "after_classifier")
        let predictions = classifierEvidence.predictions
        let localized = predictions.compactMap { prediction -> NativeRecognitionSpeciesPrediction? in
            guard classes.indices.contains(prediction.classIndex) else { return nil }
            let species = classes[prediction.classIndex]
            guard species.classIndex == prediction.classIndex,
                  species.speciesKey == prediction.speciesKey
            else {
                return nil
            }
            return NativeRecognitionSpeciesPrediction(
                classIndex: prediction.classIndex,
                speciesKey: prediction.speciesKey,
                commonNameZh: species.commonNameZh,
                confidence: prediction.confidence
            )
        }
        guard localized.count == predictions.count else {
            throw NativeRecognitionRuntimeError.invalidRuntimeSchema("classifier class order")
        }
        let outputReadyAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: TFLiteFishClassifier.modelVersion,
            stage: .classifierOutputReady,
            startedAt: outputReadyAt,
            endedAt: RecognitionTimepoint.now
        )
        await recordUnimplementedStages(context: timingContext, reason: .featureNotImplemented)
        return result(
            assessment: assessment,
            predictions: localized,
            detectorEvidence: detectorEvidence,
            classifierEvidence: classifierEvidence,
            timingContext: timingContext
        )
    }

    private func result(
        assessment: FishDetectionAssessment,
        predictions: [NativeRecognitionSpeciesPrediction],
        detectorEvidence: NativeDetectorInferenceEvidence,
        classifierEvidence: NativeClassifierInferenceEvidence?,
        timingContext: RecognitionTimingContext
    ) -> NativeRecognitionResult {
        NativeRecognitionResult(
            assessment: assessment,
            predictions: predictions,
            detectorEvidence: detectorEvidence,
            classifierEvidence: classifierEvidence,
            detectorModelVersion: ONNXFishDetector.modelVersion,
            detectorModelSHA256: ONNXFishDetector.modelSHA256,
            classifierModelVersion: TFLiteFishClassifier.modelVersion,
            classifierModelSHA256: TFLiteFishClassifier.modelSHA256,
            timingContext: timingContext,
            completedAt: RecognitionTimepoint.now
        )
    }

    private func recordUnimplementedStages(
        context: RecognitionTimingContext,
        reason: RecognitionFailureReason
    ) async {
        let visionPOCRequested = ProcessInfo.processInfo.arguments.contains("--vision-seedbox-poc")
        let notRunStages: [RecognitionStage]
        if visionPOCRequested {
            notRunStages = [.fishPathBuild, .fishPathRender]
        } else {
            notRunStages = [
                .visionSegmentation,
                .visionAssetStatus,
                .visionAssetDownload,
                .visionQualityLevel,
                .maskOutputReady,
                .maskRestore,
                .maskQualityGate,
                .fishPathBuild,
                .fishPathRender
            ]
        }
        for stage in notRunStages {
            await RecognitionDiagnostics.recordSkipped(
                context: context,
                modelVersion: "NOT_IMPLEMENTED",
                stage: stage,
                reason: reason
            )
        }
    }
}

private enum ModelAssetLocator {
    static func verifiedURL(
        in bundle: Bundle,
        name: String,
        extension fileExtension: String,
        expectedSHA256: String
    ) throws -> URL {
        guard let url = bundle.url(forResource: name, withExtension: fileExtension) else {
            throw NativeRecognitionRuntimeError.modelAssetMissing("\(name).\(fileExtension)")
        }
        let bytes = try Data(contentsOf: url, options: [.mappedIfSafe])
        let actual = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard actual == expectedSHA256 else {
            throw NativeRecognitionRuntimeError.modelChecksumMismatch("\(name).\(fileExtension)")
        }
        return url
    }
}

private actor ONNXFishDetector: FishDetectorProtocol {
    static let modelVersion = "DET_FISH_v0.3"
    static let modelSHA256 = "98257b953b0e9f8aa673572fe4a9749a730ed8a2c014a42b7c492a0e3592c9a1"

    private let modelURL: URL
    private var environment: ORTEnv?
    private var activeSession: ORTSession?

    init(modelURL: URL) {
        self.modelURL = modelURL
    }

    func detect(photo: RecognitionPhoto) async throws -> [FishDetection] {
        let context = RecognitionTimingContext(
            sessionID: UUID(),
            attemptID: UUID(),
            imageID: photo.imageID,
            photoSHA256: photo.imageSHA256
        )
        let startedAt = RecognitionTimepoint.now
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: startedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "IMAGE_INGESTION",
            stage: .imageDecode,
            startedAt: startedAt,
            endedAt: RecognitionTimepoint.now
        )
        return try await detectWithEvidence(image: image, timingContext: context).detections
    }

    func detectWithEvidence(
        image: CanonicalRGBImage,
        timingContext: RecognitionTimingContext
    ) async throws -> NativeDetectorInferenceEvidence {
        let original = try await evaluate(image, attempt: .original, timingContext: timingContext)
        guard original.assessment.status == .noFish else {
            return original.evidence
        }

        var recovered: [DetectionEvaluation] = []
        for attempt in [DetectorOrientationAttempt.clockwise90, .counterclockwise90] {
            try Task.checkCancellation()
            let retryStartedAt = RecognitionTimepoint.now
            let candidate = try await evaluate(image, attempt: attempt, timingContext: timingContext)
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .detectorOrientationRetry,
                startedAt: retryStartedAt,
                endedAt: RecognitionTimepoint.now
            )
            recovered.append(candidate)
        }

        return recovered
            .filter { $0.assessment.status != .noFish }
            .sorted(by: Self.assessmentRanksBefore)
            .first?.evidence ?? original.evidence
    }

    private func evaluate(
        _ original: CanonicalRGBImage,
        attempt: DetectorOrientationAttempt,
        timingContext: RecognitionTimingContext
    ) async throws -> DetectionEvaluation {
        let preprocessStartedAt = RecognitionTimepoint.now
        let image = original.rotated(attempt)
        let prepared = image.detectorTensor()
        let preprocessEndedAt = RecognitionTimepoint.now
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: Self.modelVersion,
            stage: .detectorPreprocess,
            startedAt: preprocessStartedAt,
            endedAt: preprocessEndedAt
        )
        RecognitionDiagnostics.persistTestInputTensor(
            context: timingContext,
            tensorName: "detector-input-\(attempt.rawValue)",
            modelID: Self.modelVersion,
            shape: [1, 3, 416, 416],
            tensorData: prepared.data
        )

        let inferenceStartedAt = RecognitionTimepoint.now
        let inference: (rows: [[Float]], values: [Float], sha256: String)
        do {
            inference = try infer(tensor: prepared.data)
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .detectorInference,
                startedAt: inferenceStartedAt,
                endedAt: RecognitionTimepoint.now
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .detectorInference,
                startedAt: inferenceStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .inferenceFailed
            )
            throw error
        }

        let selectionStartedAt = RecognitionTimepoint.now
        do {
            let decoded = try YOLOXDetectionDecoder.decode(
                rows: inference.rows,
                scale: prepared.scale,
                sourceWidth: image.width,
                sourceHeight: image.height
            )
            let mapped = decoded.map { detection in
                FishDetection(
                    confidence: detection.confidence,
                    box: DetectorOrientationRetryPolicy.mapBoxToOriginal(detection.box, from: attempt),
                    className: detection.className
                )
            }
            let assessment = FishDetectionQualityGate.assess(mapped)
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .bboxSelection,
                startedAt: selectionStartedAt,
                endedAt: RecognitionTimepoint.now
            )
            return DetectionEvaluation(
                detections: mapped,
                assessment: assessment,
                attempt: attempt,
                evidence: NativeDetectorInferenceEvidence(
                    detections: mapped,
                    inputTensorSHA256: Self.sha256(prepared.data),
                    outputTensorSHA256: inference.sha256,
                    inputTensorShape: [1, 3, 416, 416],
                    outputTensorShape: [1, 3549, 6],
                    outputValues: inference.values,
                    selectedOrientation: attempt.rawValue
                )
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .bboxSelection,
                startedAt: selectionStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .inferenceFailed
            )
            throw error
        }
    }

    private func infer(tensor data: Data) throws -> (rows: [[Float]], values: [Float], sha256: String) {
        let session = try modelSession()
        let outputNames = try session.outputNames()
        guard outputNames.count == 1,
              Set(try session.inputNames()) == Set(["images"])
        else {
            throw NativeRecognitionRuntimeError.invalidRuntimeSchema("ONNX input/output names")
        }
        let input = try ORTValue(
            tensorData: NSMutableData(data: data),
            elementType: ORTTensorElementDataType.float,
            shape: [1, 3, 416, 416].map { NSNumber(value: $0) }
        )
        let outputMap = try session.run(
            withInputs: ["images": input],
            outputNames: Set(outputNames),
            runOptions: nil
        )
        guard let output = outputMap[outputNames[0]] else {
            throw NativeRecognitionRuntimeError.invalidRuntimeSchema("ONNX output missing")
        }
        let info = try output.tensorTypeAndShapeInfo()
        let shape = info.shape.map(\.intValue)
        guard info.elementType == .float, shape == [1, 3549, 6] else {
            throw NativeRecognitionRuntimeError.invalidRuntimeSchema("ONNX output shape or dtype")
        }
        let outputData = try output.tensorData() as Data
        guard outputData.count == 3549 * 6 * MemoryLayout<Float>.size else {
            throw NativeRecognitionRuntimeError.invalidTensorData
        }
        let values = outputData.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        let rows = (0..<3549).map { row in
            let start = row * 6
            return Array(values[start..<(start + 6)])
        }
        return (rows, values, Self.sha256(outputData))
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func modelSession() throws -> ORTSession {
        if let activeSession { return activeSession }
        let environment = try ORTEnv(loggingLevel: ORTLoggingLevel.warning)
        let options = try ORTSessionOptions()
        try options.setIntraOpNumThreads(1)
        let session = try ORTSession(env: environment, modelPath: modelURL.path, sessionOptions: options)
        self.environment = environment
        activeSession = session
        return session
    }

    private static func assessmentRanksBefore(_ left: DetectionEvaluation, _ right: DetectionEvaluation) -> Bool {
        let leftPriority = assessmentPriority(left.assessment)
        let rightPriority = assessmentPriority(right.assessment)
        if leftPriority != rightPriority { return leftPriority > rightPriority }
        let leftScore = rankScore(left.assessment)
        let rightScore = rankScore(right.assessment)
        if leftScore != rightScore { return leftScore > rightScore }
        return orientationRank(left.attempt) < orientationRank(right.attempt)
    }

    private static func assessmentPriority(_ assessment: FishDetectionAssessment) -> Int {
        if assessment.isClassifierEligible { return 4 }
        if assessment.primary != nil { return 2 }
        return 0
    }

    private static func orientationRank(_ attempt: DetectorOrientationAttempt) -> Int {
        switch attempt {
        case .original: return 0
        case .clockwise90: return 1
        case .counterclockwise90: return 2
        }
    }

    private static func rankScore(_ assessment: FishDetectionAssessment) -> Float {
        guard let primary = assessment.primary else { return 0 }
        return primary.confidence * sqrt(max(primary.areaRatio, 0))
    }
}

private struct DetectionEvaluation {
    let detections: [FishDetection]
    let assessment: FishDetectionAssessment
    let attempt: DetectorOrientationAttempt
    let evidence: NativeDetectorInferenceEvidence
}

private actor TFLiteFishClassifier: FishClassifierProtocol {
    static let modelVersion = "MODEL_CROP_M1_v0.2"
    static let modelSHA256 = "29c2f2fd1608178f023b8e35edf632c0dd685df4a7ae1c3562220a7352ccce18"
    private static let inputTensorName = "serving_default_args_0"
    private static let outputTensorName = "serving_default_output_0_output"

    private let modelURL: URL
    private var interpreter: Interpreter?

    init(modelURL: URL) {
        self.modelURL = modelURL
    }

    func classify(photo: RecognitionPhoto, crop: NormalizedFishBox) async throws -> [SpeciesPrediction] {
        let context = RecognitionTimingContext(
            sessionID: UUID(),
            attemptID: UUID(),
            imageID: photo.imageID,
            photoSHA256: photo.imageSHA256
        )
        let decodeStartedAt = RecognitionTimepoint.now
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: decodeStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }
        await RecognitionDiagnostics.record(
            context: context,
            modelVersion: "IMAGE_INGESTION",
            stage: .imageDecode,
            startedAt: decodeStartedAt,
            endedAt: RecognitionTimepoint.now
        )
        return try await classify(
            image: image,
            crop: crop,
            timingContext: context
        ).predictions
    }

    func classify(
        image: CanonicalRGBImage,
        crop: NormalizedFishBox,
        timingContext: RecognitionTimingContext
    ) async throws -> NativeClassifierInferenceEvidence {
        let preprocessStartedAt = RecognitionTimepoint.now
        let tensorData: Data
        do {
            let cropPixels = crop.pixelCrop(width: image.width, height: image.height)
            let classifierCrop = try image.crop(to: crop)
            RecognitionDiagnostics.persistTestPixelImage(
                context: timingContext,
                imageName: "classifier-crop-rgb",
                width: classifierCrop.width,
                height: classifierCrop.height,
                bytes: Data(classifierCrop.pixels),
                attributes: [
                    "normalized_bbox_xyxy_top_left": [crop.x1, crop.y1, crop.x2, crop.y2],
                    "pixel_bounds_left_top_right_bottom": cropPixels.map { [$0.left, $0.top, $0.right, $0.bottom] } as Any? ?? NSNull(),
                    "bounds_convention": "floor_left_top_ceil_right_bottom_half_open",
                ]
            )
            tensorData = image.classifierTensor(source: classifierCrop)
            let preprocessEndedAt = RecognitionTimepoint.now
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierPreprocess,
                startedAt: preprocessStartedAt,
                endedAt: preprocessEndedAt
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierPreprocess,
                startedAt: preprocessStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: Self.modelVersion,
            stage: .classifierCropReady,
            startedAt: preprocessStartedAt,
            endedAt: RecognitionTimepoint.now
        )
        RecognitionDiagnostics.persistTestInputTensor(
            context: timingContext,
            tensorName: "classifier-input",
            modelID: Self.modelVersion,
            shape: [1, 3, 224, 224],
            tensorData: tensorData
        )

        let inferenceStartedAt = RecognitionTimepoint.now
        do {
            let interpreter = try modelInterpreter()
            let input = try interpreter.input(at: 0)
            guard input.name == Self.inputTensorName,
                  input.dataType == .float32,
                  input.shape.dimensions == [1, 3, 224, 224]
            else {
                throw NativeRecognitionRuntimeError.invalidRuntimeSchema("TFLite input")
            }

            try interpreter.copy(tensorData, toInputAt: 0)
            try interpreter.invoke()

            let output = try interpreter.output(at: 0)
            guard output.name == Self.outputTensorName,
                  output.dataType == .float32,
                  output.shape.dimensions == [1, 15],
                  output.data.count == 15 * MemoryLayout<Float>.size
            else {
                throw NativeRecognitionRuntimeError.invalidRuntimeSchema("TFLite output")
            }
            let logits = output.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            guard logits.count == 15, logits.allSatisfy(\.isFinite) else {
                throw NativeRecognitionRuntimeError.invalidTensorData
            }
            let classes = try FishClassCatalog.load().validatedClasses()
            let predictions = try ClassifierPredictionRanking.topK(
                logits: logits,
                classes: classes,
                limit: 3
            )
            let evidence = NativeClassifierInferenceEvidence(
                predictions: predictions,
                logits: logits,
                inputTensorSHA256: Self.sha256(tensorData),
                outputTensorSHA256: Self.sha256(output.data),
                inputTensorShape: [1, 3, 224, 224],
                outputTensorShape: [1, 15]
            )
            await RecognitionDiagnostics.recordMemory(context: timingContext, phase: "classifier_output_ready")
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierInference,
                startedAt: inferenceStartedAt,
                endedAt: RecognitionTimepoint.now
            )
            return evidence
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierInference,
                startedAt: inferenceStartedAt,
                endedAt: RecognitionTimepoint.now,
                status: .failure,
                failureReason: .inferenceFailed
            )
            throw error
        }
    }

    private func modelInterpreter() throws -> Interpreter {
        if let interpreter { return interpreter }
        var options = Interpreter.Options()
        options.threadCount = 1
        let interpreter = try Interpreter(modelPath: modelURL.path, options: options)
        try interpreter.allocateTensors()
        self.interpreter = interpreter
        return interpreter
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
