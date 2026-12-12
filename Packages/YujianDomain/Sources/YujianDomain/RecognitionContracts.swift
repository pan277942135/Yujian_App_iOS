import Foundation

public enum RecognitionStatus: String, Codable, Sendable {
    case ready
    case noFish = "no_fish"
    case uncertain
    case multipleFish = "multiple_fish"
    case incompleteFish = "incomplete_fish"
    case fishTooSmall = "fish_too_small"
}

public struct NormalizedFishBox: Codable, Equatable, Sendable {
    public let x1: Float
    public let y1: Float
    public let x2: Float
    public let y2: Float

    public init(x1: Float, y1: Float, x2: Float, y2: Float) {
        self.x1 = x1
        self.y1 = y1
        self.x2 = x2
        self.y2 = y2
    }

    public var normalized: Self {
        let left = min(x1, x2).clamped(to: 0...1)
        let top = min(y1, y2).clamped(to: 0...1)
        let right = max(x1, x2).clamped(to: 0...1)
        let bottom = max(y1, y2).clamped(to: 0...1)
        return Self(x1: left, y1: top, x2: right, y2: bottom)
    }

    public var isValid: Bool {
        [x1, y1, x2, y2].allSatisfy(\.isFinite)
            && x1 >= 0 && y1 >= 0 && x2 <= 1 && y2 <= 1
            && x1 < x2 && y1 < y2
    }

    public var width: Float { max(0, normalized.x2 - normalized.x1) }
    public var height: Float { max(0, normalized.y2 - normalized.y1) }
    public var areaRatio: Float { width * height }

    public func touchesEdge(margin: Float) -> Bool {
        let box = normalized
        return box.x1 <= margin || box.y1 <= margin
            || box.x2 >= 1 - margin || box.y2 >= 1 - margin
    }

    public func expanded(by ratio: Float) -> Self {
        let box = normalized
        let dx = box.width * ratio
        let dy = box.height * ratio
        return Self(
            x1: max(0, box.x1 - dx),
            y1: max(0, box.y1 - dy),
            x2: min(1, box.x2 + dx),
            y2: min(1, box.y2 + dy)
        )
    }

    public func pixelCrop(width: Int, height: Int) -> PixelCrop? {
        guard width > 0, height > 0, isValid else { return nil }
        let box = normalized
        let left = Int(floor(Double(box.x1) * Double(width))).clamped(to: 0...(width - 1))
        let top = Int(floor(Double(box.y1) * Double(height))).clamped(to: 0...(height - 1))
        let right = Int(ceil(Double(box.x2) * Double(width))).clamped(to: (left + 1)...width)
        let bottom = Int(ceil(Double(box.y2) * Double(height))).clamped(to: (top + 1)...height)
        return PixelCrop(left: left, top: top, right: right, bottom: bottom)
    }
}

public struct PixelCrop: Equatable, Sendable {
    public let left: Int
    public let top: Int
    public let right: Int
    public let bottom: Int

    public var width: Int { right - left }
    public var height: Int { bottom - top }
}

public struct FishDetection: Equatable, Sendable {
    public let confidence: Float
    public let box: NormalizedFishBox
    public let className: String

    public init(confidence: Float, box: NormalizedFishBox, className: String = "fish") {
        self.confidence = confidence
        self.box = box
        self.className = className
    }

    public var areaRatio: Float { box.areaRatio }
}

public struct FishDetectionAssessment: Equatable, Sendable {
    public let status: RecognitionStatus
    public let primary: FishDetection?
    public let cropBox: NormalizedFishBox?
    public let strongDetections: [FishDetection]
    public let weakDetections: [FishDetection]
    public let reason: String

    public var isClassifierEligible: Bool {
        guard cropBox != nil else { return false }
        switch status {
        case .ready, .uncertain, .incompleteFish:
            return true
        case .noFish, .multipleFish, .fishTooSmall:
            return false
        }
    }
}

public enum FishDetectionQualityGate {
    public static let modelVersion = "DET_FISH_v0.3"
    public static let contractVersion = "RECOGNITION_PIPELINE_v1"
    public static let strongConfidence: Float = 0.35
    public static let weakConfidence: Float = 0.20
    public static let nmsIoU: Float = 0.45
    public static let minimumPrimaryAreaRatio: Float = 0.08
    public static let incompleteEdgeMarginRatio: Float = 0.015
    public static let cropExpandRatio: Float = 0.15

    public static func assess(_ detections: [FishDetection]) -> FishDetectionAssessment {
        let fish = detections.filter {
            $0.className.caseInsensitiveCompare("fish") == .orderedSame
                && $0.confidence.isFinite
                && $0.box.isValid
        }.map {
            FishDetection(confidence: $0.confidence, box: $0.box.normalized, className: $0.className)
        }

        let strong = fish.filter { $0.confidence >= strongConfidence }.sorted(by: rankBefore)
        let weak = fish.filter {
            $0.confidence >= weakConfidence && $0.confidence < strongConfidence
        }.sorted(by: rankBefore)

        guard let primary = strong.first else {
            if let candidate = weak.first {
                return FishDetectionAssessment(
                    status: .uncertain,
                    primary: candidate,
                    cropBox: candidate.box.expanded(by: cropExpandRatio),
                    strongDetections: strong,
                    weakDetections: weak,
                    reason: "weak_fish_detection_only"
                )
            }
            return FishDetectionAssessment(
                status: .noFish,
                primary: nil,
                cropBox: nil,
                strongDetections: strong,
                weakDetections: weak,
                reason: "no_fish_detection_above_weak_threshold"
            )
        }

        guard strong.count == 1 else {
            return FishDetectionAssessment(
                status: .multipleFish,
                primary: primary,
                cropBox: nil,
                strongDetections: strong,
                weakDetections: weak,
                reason: "multiple_strong_fish_candidates"
            )
        }

        guard !primary.box.touchesEdge(margin: incompleteEdgeMarginRatio) else {
            return FishDetectionAssessment(
                status: .incompleteFish,
                primary: primary,
                cropBox: primary.box.expanded(by: cropExpandRatio),
                strongDetections: strong,
                weakDetections: weak,
                reason: "primary_fish_bbox_touches_image_edge"
            )
        }

        guard primary.areaRatio >= minimumPrimaryAreaRatio else {
            return FishDetectionAssessment(
                status: .fishTooSmall,
                primary: primary,
                cropBox: nil,
                strongDetections: strong,
                weakDetections: weak,
                reason: "primary_fish_area_below_minimum"
            )
        }

        return FishDetectionAssessment(
            status: .ready,
            primary: primary,
            cropBox: primary.box.expanded(by: cropExpandRatio),
            strongDetections: strong,
            weakDetections: weak,
            reason: "single_complete_fish_ready_for_classifier"
        )
    }

    private static func rankBefore(_ first: FishDetection, _ second: FishDetection) -> Bool {
        let firstScore = first.confidence * sqrt(max(first.areaRatio, 0))
        let secondScore = second.confidence * sqrt(max(second.areaRatio, 0))
        return firstScore > secondScore
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
