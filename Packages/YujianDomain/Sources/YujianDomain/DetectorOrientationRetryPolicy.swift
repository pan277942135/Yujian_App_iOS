import Foundation

public enum DetectorOrientationAttempt: String, CaseIterable, Codable, Sendable {
    case original = "ORIGINAL"
    case clockwise90 = "CW90"
    case counterclockwise90 = "CCW90"
}

public enum DetectorOrientationRetryPolicy {
    /// Match the source Android policy: rotate only when the original orientation finds no fish.
    public static func attempts(after status: RecognitionStatus) -> [DetectorOrientationAttempt] {
        status == .noFish ? DetectorOrientationAttempt.allCases : [.original]
    }

    /// Maps a box detected in a rotated view back into the original image's normalized space.
    public static func mapBoxToOriginal(
        _ box: NormalizedFishBox,
        from attempt: DetectorOrientationAttempt
    ) -> NormalizedFishBox {
        let normalized = box.normalized
        switch attempt {
        case .original:
            return normalized
        case .clockwise90:
            return NormalizedFishBox(
                x1: normalized.y1,
                y1: 1 - normalized.x2,
                x2: normalized.y2,
                y2: 1 - normalized.x1
            ).normalized
        case .counterclockwise90:
            return NormalizedFishBox(
                x1: 1 - normalized.y2,
                y1: normalized.x1,
                x2: 1 - normalized.y1,
                y2: normalized.x2
            ).normalized
        }
    }
}
