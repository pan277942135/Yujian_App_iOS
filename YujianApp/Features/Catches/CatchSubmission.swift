import Foundation

struct CatchSubmission: Sendable, Equatable {
    let clientRecordID: String
    let speciesKey: String
    let speciesName: String
    let confidence: Double
    let modelVersion: String
    let predictedSpeciesKey: String?
    let predictedSpeciesName: String?
    let predictedConfidence: Double?
    let predictedClassIndex: Int?
    let capturedAt: Date
    let lengthCentimeters: Double?
    let weightKilograms: Double?
    let location: String?
    let story: String?
    let imageFileName: String?
    let imageSHA256: String?
    let entrySource: String

    func sameAttempt(as prior: CatchSubmission) -> Bool {
        if self == prior { return true }
        // Reopening a completed recognition restores the original correction. Never overwrite it.
        return entrySource == "recognition_candidate" && imageSHA256 != nil &&
            prior.entrySource == entrySource && prior.clientRecordID == clientRecordID &&
            prior.imageSHA256 == imageSHA256 && prior.imageFileName == imageFileName &&
            prior.predictedSpeciesKey == predictedSpeciesKey &&
            prior.predictedSpeciesName == predictedSpeciesName &&
            prior.predictedClassIndex == predictedClassIndex &&
            prior.predictedConfidence == predictedConfidence && prior.confidence == confidence &&
            prior.modelVersion == modelVersion
    }
}
