import Foundation
import SwiftData

@Model
final class SavedFishCatch {
    @Attribute(.unique) var clientRecordID: String
    var speciesID: String?
    var speciesKey: String
    var speciesName: String
    var confidence: Double
    var modelVersion: String
    var predictedSpeciesKey: String?
    var predictedSpeciesName: String?
    var predictedConfidence: Double?
    var predictedClassIndex: Int?
    var capturedAt: Date
    var savedAt: Date
    var lengthCentimeters: Double?
    var weightKilograms: Double?
    var location: String?
    var story: String?
    var imageFileName: String?
    var imageSHA256: String?
    var entrySource: String
    var serverCatchID: String?
    // Existing rows have no authorization. A mask and its revision commit together.
    var contourAuthorization: String?
    var contourRevision: String?
    @Attribute(.externalStorage) var contourPayload: Data?

    init(
        clientRecordID: String,
        speciesID: String? = nil,
        speciesKey: String,
        speciesName: String,
        confidence: Double,
        modelVersion: String,
        predictedSpeciesKey: String? = nil,
        predictedSpeciesName: String? = nil,
        predictedConfidence: Double? = nil,
        predictedClassIndex: Int? = nil,
        capturedAt: Date,
        savedAt: Date = .now,
        lengthCentimeters: Double?,
        weightKilograms: Double?,
        location: String?,
        story: String?,
        imageFileName: String?,
        imageSHA256: String?,
        entrySource: String,
        serverCatchID: String? = nil
    ) {
        self.clientRecordID = clientRecordID
        self.speciesID = speciesID
        self.speciesKey = speciesKey
        self.speciesName = speciesName
        self.confidence = confidence
        self.modelVersion = modelVersion
        self.predictedSpeciesKey = predictedSpeciesKey
        self.predictedSpeciesName = predictedSpeciesName
        self.predictedConfidence = predictedConfidence
        self.predictedClassIndex = predictedClassIndex
        self.capturedAt = capturedAt
        self.savedAt = savedAt
        self.lengthCentimeters = lengthCentimeters
        self.weightKilograms = weightKilograms
        self.location = location
        self.story = story
        self.imageFileName = imageFileName
        self.imageSHA256 = imageSHA256
        self.entrySource = entrySource
        self.serverCatchID = serverCatchID
    }
}
