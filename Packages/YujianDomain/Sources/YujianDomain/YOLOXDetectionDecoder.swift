import Foundation

public enum YOLOXDetectionDecoderError: Error, Equatable {
    case invalidInputGeometry
    case invalidThreshold
}

/// Decodes the source DET_FISH output rows and applies its score threshold and class-agnostic NMS.
public enum YOLOXDetectionDecoder {
    public static func decode(
        rows: [[Float]],
        scale: Float,
        sourceWidth: Int,
        sourceHeight: Int,
        minimumConfidence: Float = FishDetectionQualityGate.weakConfidence,
        nmsIoU: Float = FishDetectionQualityGate.nmsIoU
    ) throws -> [FishDetection] {
        guard scale.isFinite, scale > 0, sourceWidth > 0, sourceHeight > 0 else {
            throw YOLOXDetectionDecoderError.invalidInputGeometry
        }
        guard minimumConfidence.isFinite, minimumConfidence >= 0,
              nmsIoU.isFinite, (0...1).contains(nmsIoU)
        else {
            throw YOLOXDetectionDecoderError.invalidThreshold
        }

        let decoded = rows.compactMap { row -> FishDetection? in
            guard row.count >= 6 else { return nil }
            let centerX = row[0]
            let centerY = row[1]
            let width = row[2]
            let height = row[3]
            let confidence = row[4] * row[5]
            guard confidence.isFinite, confidence >= minimumConfidence,
                  centerX.isFinite, centerY.isFinite,
                  width.isFinite, height.isFinite
            else {
                return nil
            }

            let box = NormalizedFishBox(
                x1: (centerX - width / 2) / scale / Float(sourceWidth),
                y1: (centerY - height / 2) / scale / Float(sourceHeight),
                x2: (centerX + width / 2) / scale / Float(sourceWidth),
                y2: (centerY + height / 2) / scale / Float(sourceHeight)
            ).normalized
            guard box.areaRatio > 0 else { return nil }
            return FishDetection(confidence: confidence, box: box)
        }

        let ranked = decoded.enumerated().sorted { first, second in
            if first.element.confidence == second.element.confidence {
                return first.offset < second.offset
            }
            return first.element.confidence > second.element.confidence
        }

        var kept: [FishDetection] = []
        for (_, candidate) in ranked {
            if kept.allSatisfy({ intersectionOverUnion(candidate.box, $0.box) <= nmsIoU }) {
                kept.append(candidate)
            }
        }
        return kept
    }

    private static func intersectionOverUnion(
        _ left: NormalizedFishBox,
        _ right: NormalizedFishBox
    ) -> Float {
        let overlapWidth = max(0, min(left.x2, right.x2) - max(left.x1, right.x1))
        let overlapHeight = max(0, min(left.y2, right.y2) - max(left.y1, right.y1))
        let intersection = overlapWidth * overlapHeight
        let union = left.areaRatio + right.areaRatio - intersection
        return union > 0 ? intersection / union : 0
    }
}
