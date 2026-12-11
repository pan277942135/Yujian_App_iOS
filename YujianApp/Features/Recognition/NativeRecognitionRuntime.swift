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

struct NativeRecognitionPreviewResult: Sendable {
    let assessment: FishDetectionAssessment
    let predictions: [NativeRecognitionSpeciesPrediction]
    let detectorModelVersion: String
    let detectorModelSHA256: String
    let classifierModelVersion: String
    let classifierModelSHA256: String
    let timingContext: RecognitionTimingContext
    let completedAt: Date
}

/// Debug-only caller surface for real model output. Release capture UI remains gated on parity.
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

    func recognize(attempt: RecognitionAttempt) async throws -> NativeRecognitionPreviewResult {
        let timingContext = RecognitionTimingContext(attempt: attempt)
        let decodeStartedAt = Date()
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(attempt.photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: decodeStartedAt,
                endedAt: Date(),
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }
        let decodeEndedAt = Date()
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

        let detections = try await detector.detect(image: image, timingContext: timingContext)
        let bboxSelectionStartedAt = Date()
        let assessment = FishDetectionQualityGate.assess(detections)
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: ONNXFishDetector.modelVersion,
            stage: .bboxSelection,
            startedAt: bboxSelectionStartedAt,
            endedAt: Date()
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
            return result(assessment: assessment, predictions: [], timingContext: timingContext)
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

        let predictions = try await classifier.classify(
            image: image,
            crop: cropBox,
            timingContext: timingContext
        )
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
        await recordUnimplementedStages(context: timingContext, reason: .featureNotImplemented)
        return result(assessment: assessment, predictions: localized, timingContext: timingContext)
    }

    private func result(
        assessment: FishDetectionAssessment,
        predictions: [NativeRecognitionSpeciesPrediction],
        timingContext: RecognitionTimingContext
    ) -> NativeRecognitionPreviewResult {
        NativeRecognitionPreviewResult(
            assessment: assessment,
            predictions: predictions,
            detectorModelVersion: ONNXFishDetector.modelVersion,
            detectorModelSHA256: ONNXFishDetector.modelSHA256,
            classifierModelVersion: TFLiteFishClassifier.modelVersion,
            classifierModelSHA256: TFLiteFishClassifier.modelSHA256,
            timingContext: timingContext,
            completedAt: Date()
        )
    }

    private func recordUnimplementedStages(
        context: RecognitionTimingContext,
        reason: RecognitionFailureReason
    ) async {
        for stage in [
            RecognitionStage.visionSegmentation,
            .maskRestore,
            .maskQualityGate,
            .fishPathBuild,
            .fishPathRender,
            .resultFormReady,
        ] {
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
        let startedAt = Date()
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: startedAt,
                endedAt: Date(),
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
            endedAt: Date()
        )
        return try await detect(image: image, timingContext: context)
    }

    func detect(image: CanonicalRGBImage, timingContext: RecognitionTimingContext) async throws -> [FishDetection] {
        let original = try await evaluate(image, attempt: .original, timingContext: timingContext)
        guard original.assessment.status == .noFish else {
            return original.detections
        }

        var recovered: [DetectionEvaluation] = []
        for attempt in [DetectorOrientationAttempt.clockwise90, .counterclockwise90] {
            try Task.checkCancellation()
            let candidate = try await evaluate(image, attempt: attempt, timingContext: timingContext)
            recovered.append(candidate)
        }

        return recovered
            .filter { $0.assessment.status != .noFish }
            .sorted(by: Self.assessmentRanksBefore)
            .first?.detections ?? []
    }

    private func evaluate(
        _ original: CanonicalRGBImage,
        attempt: DetectorOrientationAttempt,
        timingContext: RecognitionTimingContext
    ) async throws -> DetectionEvaluation {
        let preprocessStartedAt = Date()
        let image = original.rotated(attempt)
        let prepared = image.detectorTensor()
        await RecognitionDiagnostics.record(
            context: timingContext,
            modelVersion: Self.modelVersion,
            stage: .detectorPreprocess,
            startedAt: preprocessStartedAt,
            endedAt: Date()
        )

        let inferenceStartedAt = Date()
        let rows: [[Float]]
        do {
            rows = try infer(tensor: prepared.data)
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .detectorInference,
                startedAt: inferenceStartedAt,
                endedAt: Date()
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .detectorInference,
                startedAt: inferenceStartedAt,
                endedAt: Date(),
                status: .failure,
                failureReason: .inferenceFailed
            )
            throw error
        }

        let selectionStartedAt = Date()
        do {
            let decoded = try YOLOXDetectionDecoder.decode(
                rows: rows,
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
                endedAt: Date()
            )
            return DetectionEvaluation(
                detections: mapped,
                assessment: assessment,
                attempt: attempt
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .bboxSelection,
                startedAt: selectionStartedAt,
                endedAt: Date(),
                status: .failure,
                failureReason: .inferenceFailed
            )
            throw error
        }
    }

    private func infer(tensor data: Data) throws -> [[Float]] {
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
        return (0..<3549).map { row in
            let start = row * 6
            return Array(values[start..<(start + 6)])
        }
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
        let decodeStartedAt = Date()
        let image: CanonicalRGBImage
        do {
            image = try CanonicalRGBImage.decode(photo.bytes)
        } catch {
            await RecognitionDiagnostics.record(
                context: context,
                modelVersion: "IMAGE_INGESTION",
                stage: .imageDecode,
                startedAt: decodeStartedAt,
                endedAt: Date(),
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
            endedAt: Date()
        )
        return try await classify(
            image: image,
            crop: crop,
            timingContext: context
        )
    }

    func classify(
        image: CanonicalRGBImage,
        crop: NormalizedFishBox,
        timingContext: RecognitionTimingContext
    ) async throws -> [SpeciesPrediction] {
        let preprocessStartedAt = Date()
        let tensorData: Data
        do {
            tensorData = try image.classifierTensor(cropBox: crop)
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierPreprocess,
                startedAt: preprocessStartedAt,
                endedAt: Date()
            )
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierPreprocess,
                startedAt: preprocessStartedAt,
                endedAt: Date(),
                status: .failure,
                failureReason: .invalidInput
            )
            throw error
        }

        let inferenceStartedAt = Date()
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
            let maximum = logits.max() ?? 0
            let exponents = logits.map { exp(Double($0 - maximum)) }
            let denominator = exponents.reduce(0, +)
            guard denominator.isFinite, denominator > 0 else {
                throw NativeRecognitionRuntimeError.invalidTensorData
            }
            let classes = try FishClassCatalog.load().validatedClasses()
            let predictions = exponents.enumerated().map { index, value in
                SpeciesPrediction(
                    classIndex: index,
                    speciesKey: classes[index].speciesKey,
                    confidence: Float(value / denominator)
                )
            }.sorted { $0.confidence > $1.confidence }.prefix(3).map { $0 }
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierInference,
                startedAt: inferenceStartedAt,
                endedAt: Date()
            )
            return predictions
        } catch {
            await RecognitionDiagnostics.record(
                context: timingContext,
                modelVersion: Self.modelVersion,
                stage: .classifierInference,
                startedAt: inferenceStartedAt,
                endedAt: Date(),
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
}
