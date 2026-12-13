import CryptoKit
import Foundation
import ImageIO
import UIKit
@preconcurrency import VisionKit
import YujianDomain

@available(iOS 17.0, *)
@MainActor
struct VisionKitSubjectLiftCandidate {
    let index: Int
    let subject: ImageAnalysisInteraction.Subject
    let evidence: VisionKitSubjectEvidence
    let sourceImagePixelWidth: Int
    let sourceImagePixelHeight: Int
}

@available(iOS 17.0, *)
@MainActor
struct VisionKitSubjectLiftAnalysis {
    let image: UIImage
    let analysis: ImageAnalysis
    let candidates: [VisionKitSubjectLiftCandidate]
    let evidence: VisionKitSubjectLiftEvidence
}

@available(iOS 17.0, *)
@MainActor
struct VisionKitSubjectLiftOutput {
    let image: UIImage
    let pngData: Data
    let alpha: VisionKitAlphaStatistics
    let restoration: VisionKitAlphaMaskRestorationResult
    let imageForDurationMilliseconds: Double
    let pngEncodingDurationMilliseconds: Double
    let alphaAnalysisDurationMilliseconds: Double
    let totalDurationMilliseconds: Double
}

@available(iOS 17.0, *)
@MainActor
enum VisionKitSubjectLiftProvider {
    static func analyze(
        photo: PhotoDraft,
        recognition: NativeRecognitionResult,
        imageViewSize: CGSize,
        interaction: ImageAnalysisInteraction
    ) async throws -> VisionKitSubjectLiftAnalysis {
        let verifiedSHA256 = sha256(photo.data)
        guard verifiedSHA256 == photo.imageSHA256,
              verifiedSHA256 == recognition.timingContext.photoSHA256
        else {
            throw VisionKitSubjectLiftError.photoIdentityMismatch
        }
        guard ImageAnalyzer.isSupported else {
            throw VisionKitSubjectLiftError.unsupportedDevice
        }
        let imagePreparationStartedAt = ProcessInfo.processInfo.systemUptime
        guard let image = UIImage(data: photo.data), image.cgImage != nil else {
            throw VisionKitSubjectLiftError.invalidPhoto
        }
        let imagePreparationDuration = elapsedMilliseconds(since: imagePreparationStartedAt)

        interaction.preferredInteractionTypes = [.imageSubject]
        let analyzer = ImageAnalyzer()
        let configuration = ImageAnalyzer.Configuration([.visualLookUp])
        let analyzerStartedAt = ProcessInfo.processInfo.systemUptime
        let analysis = try await analyzer.analyze(image, configuration: configuration)
        let analyzerDuration = elapsedMilliseconds(since: analyzerStartedAt)

        interaction.analysis = analysis
        let discoveryStartedAt = ProcessInfo.processInfo.systemUptime
        let subjects = await interaction.subjects
        let discoveryDuration = elapsedMilliseconds(since: discoveryStartedAt)

        let orderedSubjects = subjects.sorted { lhs, rhs in
            let left = lhs.bounds
            let right = rhs.bounds
            if left.minY != right.minY { return left.minY < right.minY }
            if left.minX != right.minX { return left.minX < right.minX }
            if left.width != right.width { return left.width < right.width }
            return left.height < right.height
        }
        let imageRect = VisionKitSubjectCoordinateMapper.aspectFitRect(imageSize: image.size, in: imageViewSize)
        let encodedWidth = photo.pixelWidth ?? image.cgImage?.width ?? 0
        let encodedHeight = photo.pixelHeight ?? image.cgImage?.height ?? 0
        let uprightSize = FishMaskCoordinateMapper.uprightPixelSize(
            encodedWidth: encodedWidth,
            encodedHeight: encodedHeight,
            exifOrientation: photo.exifOrientation ?? 1
        )
        let sourceWidth = uprightSize?.width ?? 0
        let sourceHeight = uprightSize?.height ?? 0
        let candidates = orderedSubjects.enumerated().map { index, subject in
            let bounds = subject.bounds
            let normalized = VisionKitSubjectCoordinateMapper.normalizedPhotoRect(subjectBounds: bounds, imageContentRect: imageRect)
            let record = VisionKitSubjectEvidence(
                index: index,
                semanticType: "NOT_EXPOSED_BY_PUBLIC_API",
                boundsViewPoints: rectEvidence(bounds),
                boundsCoordinateSpace: "IMAGE_ANALYSIS_INTERACTION_VIEW_POINTS_TOP_LEFT",
                uprightPhotoNormalizedTopLeft: normalized.map(rectEvidence),
                boundsValid: !bounds.isNull && !bounds.isEmpty && bounds != .zero,
                imageViewSizePoints: sizeEvidence(imageViewSize),
                imageContentRectViewPoints: rectEvidence(imageRect)
            )
            return VisionKitSubjectLiftCandidate(
                index: index,
                subject: subject,
                evidence: record,
                sourceImagePixelWidth: sourceWidth,
                sourceImagePixelHeight: sourceHeight
            )
        }

        var evidence = baseEvidence(
            photo: photo,
            recognition: recognition,
            image: image,
            analyzerSupported: true
        )
        evidence.status = "ANALYSIS_COMPLETED"
        evidence.analysisStatus = "COMPLETED"
        evidence.imagePreparationDurationMilliseconds = imagePreparationDuration
        evidence.analyzerDurationMilliseconds = analyzerDuration
        evidence.subjectDiscoveryDurationMilliseconds = discoveryDuration
        evidence.subjectCount = candidates.count
        evidence.subjects = candidates.map(\.evidence)
        let association = VisionKitSubjectAssociator.associate(
            subjects: candidates.map { candidate in
                let bounds = candidate.evidence.uprightPhotoNormalizedTopLeft.map { rect in
                    CGRect(x: CGFloat(rect.x), y: CGFloat(rect.y), width: CGFloat(rect.width), height: CGFloat(rect.height))
                }
                return (index: candidate.index, normalizedBounds: bounds)
            },
            detectorBoxes: recognition.detectorEvidence.detections.map(\.box)
        )
        evidence.automaticSubjectAssociation = association
        evidence.automaticSubjectAssociationStatus = association.status
        evidence.detector.automaticAssociationStatus = association.status
        evidence.interactiveSubjectStatus = candidates.isEmpty
            ? "NO_SUBJECTS_AVAILABLE"
            : "SUBJECTS_AVAILABLE_AWAITING_USER_SELECTION"
        return VisionKitSubjectLiftAnalysis(
            image: image,
            analysis: analysis,
            candidates: candidates,
            evidence: evidence
        )
    }

    static func lift(
        candidates: [VisionKitSubjectLiftCandidate],
        selectedIndices: [Int],
        interaction: ImageAnalysisInteraction
    ) async throws -> VisionKitSubjectLiftOutput {
        let selected = Set(candidates.filter { selectedIndices.contains($0.index) }.map(\.subject))
        guard !selected.isEmpty else { throw VisionKitSubjectLiftError.noSubjectSelected }

        let startedAt = ProcessInfo.processInfo.systemUptime
        let imageForStartedAt = ProcessInfo.processInfo.systemUptime
        let image = try await interaction.image(for: selected)
        let imageForDuration = elapsedMilliseconds(since: imageForStartedAt)
        let pngEncodingStartedAt = ProcessInfo.processInfo.systemUptime
        guard let pngData = image.pngData() else {
            throw VisionKitSubjectLiftError.pngEncodingFailed
        }
        let pngEncodingDuration = elapsedMilliseconds(since: pngEncodingStartedAt)
        let alphaStartedAt = ProcessInfo.processInfo.systemUptime
        let alphaOutput = try VisionKitAlphaAnalyzer.analyzePNGOutput(pngData)
        let alphaDuration = elapsedMilliseconds(since: alphaStartedAt)
        let selectedCandidates = candidates.filter { selectedIndices.contains($0.index) }
        let restoration: VisionKitAlphaMaskRestorationResult
        if selectedCandidates.count == 1,
           let subjectCGImage = image.cgImage,
           let rect = selectedCandidates[0].evidence.uprightPhotoNormalizedTopLeft {
            restoration = VisionKitAlphaMaskRestorer.restore(
                subjectAlpha: alphaOutput.alphaBytes,
                subjectWidth: subjectCGImage.width,
                subjectHeight: subjectCGImage.height,
                sourceWidth: selectedCandidates[0].sourceImagePixelWidth,
                sourceHeight: selectedCandidates[0].sourceImagePixelHeight,
                subjectBoundsNormalizedTopLeft: CGRect(
                    x: CGFloat(rect.x),
                    y: CGFloat(rect.y),
                    width: CGFloat(rect.width),
                    height: CGFloat(rect.height)
                )
            )
        } else {
            restoration = VisionKitAlphaMaskRestorationResult(
                status: "COORDINATE_MAPPING_UNVERIFIED",
                alphaMask: nil,
                transparentPNG: nil,
                width: nil,
                height: nil,
                nonTransparentPixelCount: nil,
                nonTransparentBounds: nil,
                coordinateMapping: "NOT_RESTORED",
                failureCode: "MULTI_SUBJECT_OR_MISSING_SUBJECT_BOUNDS"
            )
        }
        return VisionKitSubjectLiftOutput(
            image: image,
            pngData: pngData,
            alpha: alphaOutput.statistics,
            restoration: restoration,
            imageForDurationMilliseconds: imageForDuration,
            pngEncodingDurationMilliseconds: pngEncodingDuration,
            alphaAnalysisDurationMilliseconds: alphaDuration,
            totalDurationMilliseconds: elapsedMilliseconds(since: startedAt)
        )
    }

    static func baseEvidence(
        photo: PhotoDraft,
        recognition: NativeRecognitionResult,
        image: UIImage?,
        analyzerSupported: Bool
    ) -> VisionKitSubjectLiftEvidence {
        let metadata = photoMetadata(photo.data)
        let imagePixels: SizeEvidence?
        if let cgImage = image?.cgImage {
            imagePixels = SizeEvidence(width: cgImage.width, height: cgImage.height)
        } else {
            imagePixels = nil
        }
        let detectionEvidence = recognition.detectorEvidence.detections.map { detection in
            VisionKitDetectionEvidence(
                className: detection.className,
                confidence: finiteDouble(detection.confidence),
                bboxXyxyNormalizedTopLeft: [
                    finiteDouble(detection.box.x1), finiteDouble(detection.box.y1),
                    finiteDouble(detection.box.x2), finiteDouble(detection.box.y2)
                ]
            )
        }
        let predictionEvidence = recognition.predictions.enumerated().map { rank, prediction in
            VisionKitPredictionEvidence(
                rank: rank + 1,
                classIndex: prediction.classIndex,
                speciesKey: prediction.speciesKey,
                commonNameZh: prediction.commonNameZh,
                confidence: finiteDouble(prediction.confidence)
            )
        }

        return VisionKitSubjectLiftEvidence(
            schemaVersion: 1,
            createdAt: ISO8601DateFormatter().string(from: .now),
            status: "NOT_STARTED",
            providerName: "VisionKit ImageAnalysisInteraction Subject Lifting",
            providerVersion: "ImageAnalyzer.visualLookUp + ImageAnalysisInteraction.imageSubject",
            attemptId: recognition.timingContext.attemptID.uuidString.lowercased(),
            photoSha256: photo.imageSHA256,
            sourceSha: recognition.timingContext.sourceSHA,
            imageAnalyzerSupported: analyzerSupported,
            analysisStatus: "NOT_STARTED",
            interactiveSubjectStatus: "PENDING",
            automaticSubjectAssociationStatus: "VISIONKIT_AUTOMATIC_SUBJECT_ASSOCIATION_PENDING",
            automaticSubjectAssociation: .notRun,
            automaticExtractionStatus: "NOT_RUN",
            productionMaskAdmitted: false,
            maskRestoreStatus: "NOT_RUN",
            restoredMaskCoordinateMapping: "NOT_RUN",
            restoredMaskSize: nil,
            restoredMaskPixelCount: nil,
            restoredMaskBounds: nil,
            restoredMaskFile: nil,
            restoredMaskSha256: nil,
            sourceImage: SourceImageEvidence(
                encodedPixelSize: SizeEvidence(width: metadata.width, height: metadata.height),
                decodedCGImagePixelSize: imagePixels,
                displayedImageSizePoints: image.map { sizeEvidence($0.size) },
                exifOrientationValue: photo.exifOrientation,
                uiImageOrientation: image.map { orientationName($0.imageOrientation) },
                orientationHandling: "UIImage(data:) preserves the encoded orientation; ImageAnalyzer.analyze(UIImage, configuration:) consumes UIImage orientation.",
                coordinateMappingStatus: "SUBJECT_BOUNDS_MAP_TO_UPRIGHT_IMAGE_VIEW; RAW_EXIF_PIXEL_MAPPING_NOT_VALIDATED"
            ),
            device: DeviceEvidence(
                platform: "iOS",
                operatingSystemVersion: UIDevice.current.systemVersion,
                deviceModel: UIDevice.current.model,
                simulatorName: ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"]
            ),
            detector: DetectorEvidence(
                modelId: recognition.detectorModelVersion,
                modelSha256: recognition.detectorModelSHA256,
                primaryBboxXyxyNormalizedTopLeft: recognition.assessment.primary.map { box in
                    [Double(box.box.x1), Double(box.box.y1), Double(box.box.x2), Double(box.box.y2)]
                },
                detections: detectionEvidence,
                automaticAssociationStatus: "NOT_RUN_IN_INTERACTIVE_POC"
            ),
            classifierPredictions: predictionEvidence,
            classifierModelId: recognition.classifierModelVersion,
            classifierModelSha256: recognition.classifierModelSHA256,
            imagePreparationDurationMilliseconds: nil,
            analyzerDurationMilliseconds: nil,
            subjectDiscoveryDurationMilliseconds: nil,
            extractionDurationMilliseconds: nil,
            imageForDurationMilliseconds: nil,
            pngEncodingDurationMilliseconds: nil,
            alphaAnalysisDurationMilliseconds: nil,
            subjectCount: 0,
            subjects: [],
            selectedSubjectIndices: [],
            selectionMethod: nil,
            extractionStatus: "NOT_STARTED",
            selectedSubjectImageFile: nil,
            selectedSubjectImageSha256: nil,
            selectedSubjectImagePixelSize: nil,
            alphaStatistics: nil,
            manualVisualReviewStatus: "PENDING_USER_ON_DEVICE",
            failure: nil
        )
    }

    static func failureEvidence(
        photo: PhotoDraft,
        recognition: NativeRecognitionResult,
        error: Error
    ) -> VisionKitSubjectLiftEvidence {
        let supported = ImageAnalyzer.isSupported
        var evidence = baseEvidence(
            photo: photo,
            recognition: recognition,
            image: UIImage(data: photo.data),
            analyzerSupported: supported
        )
        let failure = VisionKitFailureEvidence(errorDomain: (error as NSError).domain,
                                               errorCode: (error as NSError).code,
                                               errorType: String(describing: type(of: error)))
        evidence.status = "ANALYSIS_FAILED"
        evidence.analysisStatus = supported ? "FAILED" : "UNSUPPORTED_DEVICE"
        evidence.interactiveSubjectStatus = "PENDING"
        evidence.failure = failure
        return evidence
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private static func photoMetadata(_ data: Data) -> (width: Int?, height: Int?) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return (nil, nil) }
        return (
            (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue,
            (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue
        )
    }

    private static func rectEvidence(_ rect: CGRect) -> RectEvidence {
        RectEvidence(x: Double(rect.origin.x), y: Double(rect.origin.y),
                     width: Double(rect.width), height: Double(rect.height))
    }

    private static func sizeEvidence(_ size: CGSize) -> SizeEvidence {
        SizeEvidence(width: Double(size.width), height: Double(size.height))
    }

    private static func orientationName(_ orientation: UIImage.Orientation) -> String {
        return switch orientation {
        case .up: "up"
        case .down: "down"
        case .left: "left"
        case .right: "right"
        case .upMirrored: "up_mirrored"
        case .downMirrored: "down_mirrored"
        case .leftMirrored: "left_mirrored"
        case .rightMirrored: "right_mirrored"
        @unknown default: "unknown_\(orientation.rawValue)"
        }
    }

    private static func finiteDouble(_ value: Float) -> Double? {
        value.isFinite ? Double(value) : nil
    }

    private static func elapsedMilliseconds(since start: TimeInterval) -> Double {
        max(0, (ProcessInfo.processInfo.systemUptime - start) * 1_000)
    }
}

enum VisionKitSubjectLiftError: Error, LocalizedError {
    case unsupportedDevice
    case invalidPhoto
    case photoIdentityMismatch
    case noSubjectSelected
    case pngEncodingFailed
    case invalidPNG
    case invalidPixelBuffer

    var errorDescription: String? {
        return switch self {
        case .unsupportedDevice:
            "此设备不支持 VisionKit 图片分析。"
        case .invalidPhoto:
            "无法读取这张照片的图像数据。"
        case .photoIdentityMismatch:
            "照片 SHA256 与本次识别身份不一致。"
        case .noSubjectSelected:
            "请先点按鱼体，或长按后读取 VisionKit 高亮主体。"
        case .pngEncodingFailed:
            "VisionKit 主体图无法编码为 PNG。"
        case .invalidPNG:
            "VisionKit 输出不是有效 PNG。"
        case .invalidPixelBuffer:
            "无法读取 PNG Alpha 像素。"
        }
    }
}

struct SizeEvidence: Codable, Equatable {
    let width: Double?
    let height: Double?

    init(width: Int?, height: Int?) {
        self.width = width.map(Double.init)
        self.height = height.map(Double.init)
    }

    init(width: Double?, height: Double?) {
        self.width = width
        self.height = height
    }
}

struct RectEvidence: Codable, Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

struct VisionKitSubjectEvidence: Codable, Equatable {
    let index: Int
    let semanticType: String
    let boundsViewPoints: RectEvidence
    let boundsCoordinateSpace: String
    let uprightPhotoNormalizedTopLeft: RectEvidence?
    let boundsValid: Bool
    let imageViewSizePoints: SizeEvidence
    let imageContentRectViewPoints: RectEvidence
}

struct VisionKitDetectionEvidence: Codable, Equatable {
    let className: String
    let confidence: Double?
    let bboxXyxyNormalizedTopLeft: [Double?]
}

struct SourceImageEvidence: Codable, Equatable {
    let encodedPixelSize: SizeEvidence
    let decodedCGImagePixelSize: SizeEvidence?
    let displayedImageSizePoints: SizeEvidence?
    let exifOrientationValue: Int?
    let uiImageOrientation: String?
    let orientationHandling: String
    let coordinateMappingStatus: String
}

struct DeviceEvidence: Codable, Equatable {
    let platform: String
    let operatingSystemVersion: String
    let deviceModel: String
    let simulatorName: String?
}

struct DetectorEvidence: Codable, Equatable {
    let modelId: String
    let modelSha256: String
    let primaryBboxXyxyNormalizedTopLeft: [Double]?
    let detections: [VisionKitDetectionEvidence]
    var automaticAssociationStatus: String
}

struct VisionKitPredictionEvidence: Codable, Equatable {
    let rank: Int
    let classIndex: Int
    let speciesKey: String
    let commonNameZh: String
    let confidence: Double?
}

struct VisionKitFailureEvidence: Codable, Equatable {
    let errorDomain: String
    let errorCode: Int
    let errorType: String
}

struct VisionKitAlphaBounds: Codable, Equatable {
    let minX: Int
    let minY: Int
    let maxX: Int
    let maxY: Int
}

struct VisionKitAlphaStatistics: Codable, Equatable {
    let width: Int
    let height: Int
    let nonTransparentPixelCount: Int
    let fullyOpaquePixelCount: Int
    let nonTransparentBounds: VisionKitAlphaBounds?
    let connectedComponentCount8: Int
    let largestConnectedComponentPixelCount8: Int
    let connectivity: String
}

struct VisionKitSubjectLiftEvidence: Codable, Equatable {
    let schemaVersion: Int
    let createdAt: String
    var status: String
    let providerName: String
    let providerVersion: String
    let attemptId: String
    let photoSha256: String
    let sourceSha: String?
    let imageAnalyzerSupported: Bool
    var analysisStatus: String
    var interactiveSubjectStatus: String
    var automaticSubjectAssociationStatus: String
    var automaticSubjectAssociation: VisionKitSubjectAssociationEvidence?
    var automaticExtractionStatus: String?
    let productionMaskAdmitted: Bool
    var maskRestoreStatus: String?
    var restoredMaskCoordinateMapping: String?
    var restoredMaskSize: SizeEvidence?
    var restoredMaskPixelCount: Int?
    var restoredMaskBounds: VisionKitAlphaBounds?
    var restoredMaskFile: String?
    var restoredMaskSha256: String?
    let sourceImage: SourceImageEvidence
    let device: DeviceEvidence
    var detector: DetectorEvidence
    let classifierPredictions: [VisionKitPredictionEvidence]
    let classifierModelId: String
    let classifierModelSha256: String
    var imagePreparationDurationMilliseconds: Double?
    var analyzerDurationMilliseconds: Double?
    var subjectDiscoveryDurationMilliseconds: Double?
    var extractionDurationMilliseconds: Double?
    var imageForDurationMilliseconds: Double?
    var pngEncodingDurationMilliseconds: Double?
    var alphaAnalysisDurationMilliseconds: Double?
    var subjectCount: Int
    var subjects: [VisionKitSubjectEvidence]
    var selectedSubjectIndices: [Int]
    var selectionMethod: String?
    var extractionStatus: String
    var selectedSubjectImageFile: String?
    var selectedSubjectImageSha256: String?
    var selectedSubjectImagePixelSize: SizeEvidence?
    var alphaStatistics: VisionKitAlphaStatistics?
    var manualVisualReviewStatus: String
    var failure: VisionKitFailureEvidence?

    func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.keyEncodingStrategy = .convertToSnakeCase
        return try encoder.encode(self)
    }
}

enum VisionKitAlphaAnalyzer {
    static func analyzePNG(_ data: Data) throws -> VisionKitAlphaStatistics {
        try analyzePNGOutput(data).statistics
    }

    static func analyzePNGOutput(_ data: Data) throws -> (statistics: VisionKitAlphaStatistics, alphaBytes: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0,
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw VisionKitSubjectLiftError.invalidPNG }

        let width = image.width
        let height = image.height
        guard width > 0, height > 0, width <= Int.max / 4 / height else {
            throw VisionKitSubjectLiftError.invalidPixelBuffer
        }
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let didRender = rgba.withUnsafeMutableBytes { buffer -> Bool in
            guard let baseAddress = buffer.baseAddress,
                  let context = CGContext(
                    data: baseAddress,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo(
                        rawValue: CGImageAlphaInfo.premultipliedLast.rawValue
                            | CGBitmapInfo.byteOrder32Big.rawValue
                    ).rawValue
                  )
            else { return false }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didRender else { throw VisionKitSubjectLiftError.invalidPixelBuffer }
        var alpha = [UInt8](repeating: 0, count: width * height)
        for pixel in 0..<alpha.count {
            alpha[pixel] = rgba[pixel * 4 + 3]
        }
        return (
            try analyzeRGBA(rgba, width: width, height: height),
            Data(alpha)
        )
    }

    static func analyzeRGBA(_ rgba: Data, width: Int, height: Int) throws -> VisionKitAlphaStatistics {
        guard width > 0, height > 0,
              width <= Int.max / 4 / height,
              rgba.count == width * height * 4
        else { throw VisionKitSubjectLiftError.invalidPixelBuffer }
        return try analyzePixels(width: width, height: height) { rgba[$0 * 4 + 3] }
    }

    private static func analyzeRGBA(_ rgba: [UInt8], width: Int, height: Int) throws -> VisionKitAlphaStatistics {
        guard width > 0, height > 0,
              width <= Int.max / 4 / height,
              rgba.count == width * height * 4
        else { throw VisionKitSubjectLiftError.invalidPixelBuffer }
        return try analyzePixels(width: width, height: height) { rgba[$0 * 4 + 3] }
    }

    static func analyzeAlphaBytes(_ alpha: Data, width: Int, height: Int) throws -> VisionKitAlphaStatistics {
        guard width > 0, height > 0,
              width <= Int.max / height,
              alpha.count == width * height
        else { throw VisionKitSubjectLiftError.invalidPixelBuffer }
        return try analyzePixels(width: width, height: height) { alpha[$0] }
    }

    private static func analyzePixels(
        width: Int,
        height: Int,
        alphaAt: (Int) -> UInt8
    ) throws -> VisionKitAlphaStatistics {
        var parent = [Int](repeating: 0, count: 1)
        var componentArea = [Int](repeating: 0, count: 1)
        var previousRuns: [AlphaRun] = []
        var foregroundCount = 0
        var opaqueCount = 0
        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1

        for y in 0..<height {
            var currentRuns: [AlphaRun] = []
            var x = 0
            var nextPreviousRunIndex = 0
            while x < width {
                while x < width, alphaAt(y * width + x) == 0 { x += 1 }
                guard x < width else { break }
                let startX = x
                while x < width, alphaAt(y * width + x) > 0 {
                    let alpha = alphaAt(y * width + x)
                    if alpha == 255 { opaqueCount += 1 }
                    foregroundCount += 1
                    minX = min(minX, x)
                    maxX = max(maxX, x)
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                    x += 1
                }
                let endX = x - 1
                let label = makeSet(
                    area: endX - startX + 1,
                    parent: &parent,
                    componentArea: &componentArea
                )
                while nextPreviousRunIndex < previousRuns.count,
                      previousRuns[nextPreviousRunIndex].endX < startX - 1 {
                    nextPreviousRunIndex += 1
                }
                var overlapIndex = nextPreviousRunIndex
                while overlapIndex < previousRuns.count,
                      previousRuns[overlapIndex].startX <= endX + 1 {
                    let prior = previousRuns[overlapIndex]
                    union(label, prior.label, parent: &parent, area: &componentArea)
                    overlapIndex += 1
                }
                currentRuns.append(AlphaRun(startX: startX, endX: endX, label: label))
            }
            previousRuns = currentRuns
        }

        var componentCount = 0
        var largestArea = 0
        if parent.count > 1 {
            for label in 1..<parent.count {
                let root = findRoot(label, parent: &parent)
                if root == label {
                    componentCount += 1
                    largestArea = max(largestArea, componentArea[root])
                }
            }
        }

        return VisionKitAlphaStatistics(
            width: width,
            height: height,
            nonTransparentPixelCount: foregroundCount,
            fullyOpaquePixelCount: opaqueCount,
            nonTransparentBounds: foregroundCount == 0
                ? nil
                : VisionKitAlphaBounds(minX: minX, minY: minY, maxX: maxX, maxY: maxY),
            connectedComponentCount8: componentCount,
            largestConnectedComponentPixelCount8: largestArea,
            connectivity: "8_CONNECTED_ALPHA_GREATER_THAN_ZERO"
        )
    }

    private static func makeSet(
        area: Int,
        parent: inout [Int],
        componentArea: inout [Int]
    ) -> Int {
        let label = parent.count
        parent.append(label)
        componentArea.append(area)
        return label
    }

    private static func findRoot(_ label: Int, parent: inout [Int]) -> Int {
        let currentParent = parent[label]
        guard currentParent != label else { return label }
        let root = findRoot(currentParent, parent: &parent)
        parent[label] = root
        return root
    }

    private static func union(
        _ lhs: Int,
        _ rhs: Int,
        parent: inout [Int],
        area: inout [Int]
    ) {
        var leftRoot = findRoot(lhs, parent: &parent)
        var rightRoot = findRoot(rhs, parent: &parent)
        guard leftRoot != rightRoot else { return }
        if area[leftRoot] < area[rightRoot] { swap(&leftRoot, &rightRoot) }
        parent[rightRoot] = leftRoot
        area[leftRoot] += area[rightRoot]
    }

    private struct AlphaRun {
        let startX: Int
        let endX: Int
        let label: Int
    }
}

@available(iOS 17.0, *)
@MainActor
enum VisionKitSubjectLiftEvidenceStore {
    static func persist(
        evidence: VisionKitSubjectLiftEvidence,
        selectedSubjectPNG: Data?,
        restoredMaskPNG: Data? = nil
    ) throws -> URL {
        let directory = evidenceDirectory(attemptID: evidence.attemptId)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let reportData = try evidence.jsonData()
        let reportURL = directory.appendingPathComponent("visionkit-subject-lift.json")
        try reportData.write(to: reportURL, options: .atomic)

        var payloads: [(String, Data)] = [("visionkit-subject-lift.json", reportData)]
        if let selectedSubjectPNG {
            let imageURL = directory.appendingPathComponent("subject-selected.png")
            try selectedSubjectPNG.write(to: imageURL, options: .atomic)
            payloads.append(("subject-selected.png", selectedSubjectPNG))
        }
        if let restoredMaskPNG {
            let maskURL = directory.appendingPathComponent("restored-original-alpha-mask.png")
            try restoredMaskPNG.write(to: maskURL, options: .atomic)
            payloads.append(("restored-original-alpha-mask.png", restoredMaskPNG))
        }

        let resultSummary = try JSONSerialization.data(
            withJSONObject: [
                "attempt_id": evidence.attemptId,
                "photo_sha256": evidence.photoSha256,
                "pipeline_status": "VISIONKIT_SUBJECT_LIFT_DIAGNOSTIC_ONLY",
                "mask_admitted_to_production": false,
                "mask_restore_status": evidence.maskRestoreStatus as Any? ?? NSNull(),
                "restored_mask_included": restoredMaskPNG != nil
            ],
            options: [.sortedKeys, .withoutEscapingSlashes]
        )
        payloads.append(("result_summary.json", resultSummary))
        let fileManifest = payloads.map { path, data in
            ["path": path, "size_bytes": data.count, "sha256": VisionKitSubjectLiftProvider.sha256(data)] as [String: Any]
        }
        let manifestObject: [String: Any] = [
            "schema_version": 1,
            "status": evidence.status,
            "attempt_id": evidence.attemptId,
            "photo_sha256": evidence.photoSha256,
            "source_sha": evidence.sourceSha as Any? ?? NSNull(),
            "archive_round_trip_validation": "PASS_APP_ZIP_READER_AND_IDENTITY",
            "privacy": [
                "original_photo_included": false,
                "subject_png_included": selectedSubjectPNG != nil,
                "user_photo_bytes_included": false,
                "restored_mask_included": restoredMaskPNG != nil
            ],
            "files": fileManifest
        ]
        let manifestData = try JSONSerialization.data(
            withJSONObject: manifestObject,
            options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        )
        try manifestData.write(to: directory.appendingPathComponent("manifest.json"), options: .atomic)
        try resultSummary.write(to: directory.appendingPathComponent("result_summary.json"), options: .atomic)
        let archiveFiles = [RecognitionEvidenceFile(path: "manifest.json", contents: manifestData)]
            + payloads.map { RecognitionEvidenceFile(path: $0.0, contents: $0.1) }
        let archive = try RecognitionEvidenceArchive.make(files: archiveFiles)
        let inMemoryContents = try RecognitionEvidenceZIPContents.read(
            data: archive,
            expectedAttemptID: evidence.attemptId
        )
        guard inMemoryContents.photoSHA256 == evidence.photoSha256 else {
            throw VisionKitSubjectLiftStoreError.archiveIdentityMismatch
        }
        let archiveURL = directory.appendingPathComponent(
            "visionkit-subject-lift-\(String(evidence.attemptId.prefix(8))).zip"
        )
        try archive.write(to: archiveURL, options: .atomic)
        let reopenedContents = try RecognitionEvidenceZIPContents.read(
            from: archiveURL,
            expectedAttemptID: evidence.attemptId
        )
        guard reopenedContents.photoSHA256 == evidence.photoSha256 else {
            throw VisionKitSubjectLiftStoreError.archiveIdentityMismatch
        }
        return archiveURL
    }

    static func loadExisting(
        attemptID: String,
        expectedPhotoSHA256: String
    ) throws -> (evidence: VisionKitSubjectLiftEvidence, png: Data?, restoredMaskPNG: Data?, archiveURL: URL)? {
        let directory = evidenceDirectory(attemptID: attemptID)
        let reportURL = directory.appendingPathComponent("visionkit-subject-lift.json")
        guard FileManager.default.fileExists(atPath: reportURL.path) else { return nil }
        let reportData = try Data(contentsOf: reportURL)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let evidence = try decoder.decode(VisionKitSubjectLiftEvidence.self, from: reportData)
        guard evidence.attemptId == attemptID.lowercased(),
              evidence.photoSha256 == expectedPhotoSHA256
        else { throw VisionKitSubjectLiftStoreError.photoIdentityMismatch }

        let archiveURL = directory.appendingPathComponent(
            "visionkit-subject-lift-\(String(attemptID.prefix(8))).zip"
        )
        let zipContents = try RecognitionEvidenceZIPContents.read(from: archiveURL, expectedAttemptID: attemptID)
        guard zipContents.photoSHA256 == expectedPhotoSHA256 else {
            throw VisionKitSubjectLiftStoreError.archiveIdentityMismatch
        }

        var png: Data?
        if let expectedPNGHash = evidence.selectedSubjectImageSha256 {
            let imageURL = directory.appendingPathComponent("subject-selected.png")
            let imageData = try Data(contentsOf: imageURL)
            guard VisionKitSubjectLiftProvider.sha256(imageData) == expectedPNGHash else {
                throw VisionKitSubjectLiftStoreError.subjectImageChecksumMismatch
            }
            png = imageData
        }
        var restoredMaskPNG: Data?
        if let expectedMaskHash = evidence.restoredMaskSha256 {
            guard let restoredMaskFile = evidence.restoredMaskFile,
                  restoredMaskFile == "restored-original-alpha-mask.png"
            else {
                throw VisionKitSubjectLiftStoreError.subjectImageChecksumMismatch
            }
            let maskURL = directory.appendingPathComponent(restoredMaskFile)
            let maskData = try Data(contentsOf: maskURL)
            guard VisionKitSubjectLiftProvider.sha256(maskData) == expectedMaskHash else {
                throw VisionKitSubjectLiftStoreError.subjectImageChecksumMismatch
            }
            restoredMaskPNG = maskData
        }
        return (evidence, png, restoredMaskPNG, archiveURL)
    }

    static func evidenceDirectory(attemptID: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecognitionEvidence", isDirectory: true)
            .appendingPathComponent("VisionKitSubjectLift", isDirectory: true)
            .appendingPathComponent(attemptID, isDirectory: true)
    }
}

enum VisionKitSubjectLiftStoreError: Error {
    case photoIdentityMismatch
    case archiveIdentityMismatch
    case subjectImageChecksumMismatch
}
