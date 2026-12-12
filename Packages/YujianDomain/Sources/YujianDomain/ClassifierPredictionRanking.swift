import Foundation

public enum ClassifierPredictionRankingError: Error, Equatable {
    case invalidLogitCount
    case invalidLogit
    case invalidLimit
    case invalidClassMap
}

/// Converts classifier logits into ordered, class-map-backed probabilities.
/// Array position is prediction rank; `classIndex` remains the stable model index.
public enum ClassifierPredictionRanking {
    public static func topK(
        logits: [Float],
        classes: [ModelSpecies],
        limit: Int = 3
    ) throws -> [SpeciesPrediction] {
        guard !logits.isEmpty, logits.count == classes.count else {
            throw ClassifierPredictionRankingError.invalidLogitCount
        }
        guard limit > 0 else {
            throw ClassifierPredictionRankingError.invalidLimit
        }
        guard logits.allSatisfy(\.isFinite) else {
            throw ClassifierPredictionRankingError.invalidLogit
        }
        guard classes.enumerated().allSatisfy({ offset, species in
            species.classIndex == offset && !species.speciesKey.isEmpty
        }) else {
            throw ClassifierPredictionRankingError.invalidClassMap
        }

        let maximum = logits.max() ?? 0
        let exponentials = logits.map { exp(Double($0 - maximum)) }
        let denominator = exponentials.reduce(0, +)
        guard denominator.isFinite, denominator > 0 else {
            throw ClassifierPredictionRankingError.invalidLogit
        }

        return exponentials.enumerated().map { classIndex, value in
            SpeciesPrediction(
                classIndex: classIndex,
                speciesKey: classes[classIndex].speciesKey,
                confidence: Float(value / denominator)
            )
        }
        .sorted {
            if $0.confidence == $1.confidence {
                return $0.classIndex < $1.classIndex
            }
            return $0.confidence > $1.confidence
        }
        .prefix(limit)
        .map { $0 }
    }
}
