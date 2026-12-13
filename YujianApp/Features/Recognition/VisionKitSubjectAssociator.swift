import CoreGraphics
import Foundation
import YujianDomain

enum VisionKitSubjectCoordinateMapper {
    static func aspectFitRect(imageSize: CGSize, in viewSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0,
              viewSize.width > 0, viewSize.height > 0
        else { return .zero }
        let scale = min(viewSize.width / imageSize.width, viewSize.height / imageSize.height)
        let width = imageSize.width * scale
        let height = imageSize.height * scale
        return CGRect(x: (viewSize.width - width) / 2,
                      y: (viewSize.height - height) / 2,
                      width: width,
                      height: height)
    }

    static func normalizedPhotoRect(subjectBounds: CGRect, imageContentRect: CGRect) -> CGRect? {
        guard !imageContentRect.isEmpty, !subjectBounds.isNull, !subjectBounds.isEmpty else { return nil }
        let normalized = CGRect(
            x: (subjectBounds.minX - imageContentRect.minX) / imageContentRect.width,
            y: (subjectBounds.minY - imageContentRect.minY) / imageContentRect.height,
            width: subjectBounds.width / imageContentRect.width,
            height: subjectBounds.height / imageContentRect.height
        )
        let clipped = normalized.intersection(CGRect(x: 0, y: 0, width: 1, height: 1))
        return clipped.isNull || clipped.isEmpty ? nil : clipped
    }
}

struct VisionKitSubjectMatchEvidence: Codable, Equatable {
    let subjectIndex: Int
    let detectionIndex: Int
    let subjectAreaRatio: Double
    let subjectCenterNormalizedTopLeft: [Double]
    let intersectionOverUnion: Double
    let detectorBoxCoverage: Double
    let subjectCoverage: Double
    let centerDistance: Double
    let subjectIntersectsMultipleDetections: Bool
    let selectedByOneToOneMatcher: Bool
    let status: String
}

struct VisionKitSubjectAssociationEvidence: Codable, Equatable {
    let status: String
    let matches: [VisionKitSubjectMatchEvidence]
    let selectedSubjectIndices: [Int]
    let productionAssociationAdmitted: Bool
    let note: String

    static var notRun: Self {
        Self(
            status: "VISIONKIT_AUTOMATIC_SUBJECT_ASSOCIATION_PENDING",
            matches: [],
            selectedSubjectIndices: [],
            productionAssociationAdmitted: false,
            note: "Geometry matching is not equivalent to successful automatic subject extraction on a real iPhone."
        )
    }
}

enum VisionKitSubjectAssociator {
    static let minimumDetectorBoxCoverage = 0.25
    static let minimumIoU = 0.10
    static let ambiguityMargin = 0.05

    static func associate(
        subjects: [(index: Int, normalizedBounds: CGRect?)],
        detectorBoxes: [NormalizedFishBox]
    ) -> VisionKitSubjectAssociationEvidence {
        guard !subjects.isEmpty else {
            return result("NO_SUBJECTS_AVAILABLE", matches: [], selected: [])
        }
        guard !detectorBoxes.isEmpty else {
            return result("NO_DETECTOR_BOXES", matches: [], selected: [])
        }

        let usableSubjects = subjects.compactMap { item -> (index: Int, rect: CGRect)? in
            guard let rect = item.normalizedBounds,
                  !rect.isNull, !rect.isEmpty,
                  rect.minX >= 0, rect.minY >= 0, rect.maxX <= 1, rect.maxY <= 1
            else { return nil }
            return (item.index, rect)
        }
        let boxes = detectorBoxes.enumerated().compactMap { index, box -> (index: Int, rect: CGRect)? in
            guard box.isValid else { return nil }
            return (
                index,
                CGRect(x: CGFloat(box.x1), y: CGFloat(box.y1), width: CGFloat(box.width), height: CGFloat(box.height))
            )
        }
        guard !usableSubjects.isEmpty, !boxes.isEmpty else {
            return result("NO_VALID_NORMALIZED_GEOMETRY", matches: [], selected: [])
        }

        var pairs: [Pair] = []
        for subject in usableSubjects {
            for detection in boxes {
                let intersection = subject.rect.intersection(detection.rect)
                guard !intersection.isNull, !intersection.isEmpty else { continue }
                let intersectionArea = Double(intersection.width * intersection.height)
                let subjectArea = Double(subject.rect.width * subject.rect.height)
                let detectionArea = Double(detection.rect.width * detection.rect.height)
                let union = subjectArea + detectionArea - intersectionArea
                guard subjectArea > 0, detectionArea > 0, union > 0 else { continue }
                let detectorCoverage = intersectionArea / detectionArea
                let subjectCoverage = intersectionArea / subjectArea
                let subjectCenter = CGPoint(x: subject.rect.midX, y: subject.rect.midY)
                let detectorCenter = CGPoint(x: detection.rect.midX, y: detection.rect.midY)
                let centerDistance = hypot(
                    Double(subjectCenter.x - detectorCenter.x),
                    Double(subjectCenter.y - detectorCenter.y)
                )
                let crossingCount = boxes.filter { other in
                    let overlap = subject.rect.intersection(other.rect)
                    return !overlap.isNull
                        && !overlap.isEmpty
                        && Double(overlap.width * overlap.height) / subjectArea >= 0.10
                }.count
                pairs.append(Pair(
                    subjectIndex: subject.index,
                    detectionIndex: detection.index,
                    subjectAreaRatio: subjectArea,
                    subjectCenterX: Double(subjectCenter.x),
                    subjectCenterY: Double(subjectCenter.y),
                    iou: intersectionArea / union,
                    detectorCoverage: detectorCoverage,
                    subjectCoverage: subjectCoverage,
                    centerDistance: centerDistance,
                    crossesMultipleDetections: crossingCount > 1
                ))
            }
        }
        guard !pairs.isEmpty else {
            return result("NO_SUBJECT_INTERSECTS_DETECTOR_BOX", matches: [], selected: [])
        }

        var ambiguousDetectionIndices = Set<Int>()
        for detection in boxes {
            let candidates = pairs
                .filter { $0.detectionIndex == detection.index }
                .sorted { $0.iou > $1.iou }
            guard candidates.count > 1,
                  candidates[0].iou >= minimumIoU,
                  candidates[0].iou - candidates[1].iou < ambiguityMargin
            else { continue }
            ambiguousDetectionIndices.insert(detection.index)
        }

        var selectedPairs: [Pair] = []
        var usedSubjects = Set<Int>()
        var usedDetections = Set<Int>()
        for pair in pairs.sorted(by: { $0.iou > $1.iou }) {
            guard pair.iou >= minimumIoU,
                  pair.detectorCoverage >= minimumDetectorBoxCoverage,
                  !pair.crossesMultipleDetections,
                  !ambiguousDetectionIndices.contains(pair.detectionIndex),
                  !usedSubjects.contains(pair.subjectIndex),
                  !usedDetections.contains(pair.detectionIndex)
            else { continue }
            selectedPairs.append(pair)
            usedSubjects.insert(pair.subjectIndex)
            usedDetections.insert(pair.detectionIndex)
        }

        let isAmbiguous = !ambiguousDetectionIndices.isEmpty || pairs.contains(where: \.crossesMultipleDetections)
        let selectedSet = Set(selectedPairs.map { "\($0.subjectIndex):\($0.detectionIndex)" })
        let evidencePairs = pairs.map { pair in
            VisionKitSubjectMatchEvidence(
                subjectIndex: pair.subjectIndex,
                detectionIndex: pair.detectionIndex,
                subjectAreaRatio: pair.subjectAreaRatio,
                subjectCenterNormalizedTopLeft: [pair.subjectCenterX, pair.subjectCenterY],
                intersectionOverUnion: pair.iou,
                detectorBoxCoverage: pair.detectorCoverage,
                subjectCoverage: pair.subjectCoverage,
                centerDistance: pair.centerDistance,
                subjectIntersectsMultipleDetections: pair.crossesMultipleDetections,
                selectedByOneToOneMatcher: selectedSet.contains("\(pair.subjectIndex):\(pair.detectionIndex)"),
                status: ambiguousDetectionIndices.contains(pair.detectionIndex) || pair.crossesMultipleDetections
                    ? "AMBIGUOUS"
                    : (selectedSet.contains("\(pair.subjectIndex):\(pair.detectionIndex)") ? "GEOMETRY_MATCHED" : "BELOW_GEOMETRY_GATE")
            )
        }
        let status = isAmbiguous
            ? "AMBIGUOUS"
            : (selectedPairs.isEmpty ? "NO_MATCH_ABOVE_GEOMETRY_GATE" : "GEOMETRY_MATCHED_AUTOMATIC_SELECTION_UNVALIDATED")
        return result(status, matches: evidencePairs, selected: selectedPairs.map(\.subjectIndex))
    }

    private static func result(
        _ status: String,
        matches: [VisionKitSubjectMatchEvidence],
        selected: [Int]
    ) -> VisionKitSubjectAssociationEvidence {
        VisionKitSubjectAssociationEvidence(
            status: status,
            matches: matches,
            selectedSubjectIndices: selected,
            productionAssociationAdmitted: false,
            note: "A geometry candidate does not prove that ImageAnalysisInteraction can extract it without a user selection."
        )
    }

    private struct Pair {
        let subjectIndex: Int
        let detectionIndex: Int
        let subjectAreaRatio: Double
        let subjectCenterX: Double
        let subjectCenterY: Double
        let iou: Double
        let detectorCoverage: Double
        let subjectCoverage: Double
        let centerDistance: Double
        let crossesMultipleDetections: Bool
    }
}
