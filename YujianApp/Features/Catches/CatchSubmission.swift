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
        // The caller restores a completed correction before resubmitting it.
        // Equal photo or prediction alone does not authorize changed business fields.
        self == prior
    }
}
