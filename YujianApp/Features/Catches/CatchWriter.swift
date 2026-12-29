import Foundation
import SwiftData
import os
import CryptoKit

extension CatchSubmission {
    static func snapshot(_ row: SavedFishCatch) -> CatchSubmission {
        CatchSubmission(
            clientRecordID: row.clientRecordID,
            speciesKey: row.speciesKey,
            speciesName: row.speciesName,
            confidence: row.confidence,
            modelVersion: row.modelVersion,
            predictedSpeciesKey: row.predictedSpeciesKey,
            predictedSpeciesName: row.predictedSpeciesName,
            predictedConfidence: row.predictedConfidence,
            predictedClassIndex: row.predictedClassIndex,
            capturedAt: row.capturedAt,
            lengthCentimeters: row.lengthCentimeters,
            weightKilograms: row.weightKilograms,
            location: row.location,
            story: row.story,
            imageFileName: row.imageFileName,
            imageSHA256: row.imageSHA256,
            entrySource: row.entrySource
        )
    }

    func makeRecord() -> SavedFishCatch {
        SavedFishCatch(
            clientRecordID: clientRecordID,
            speciesKey: speciesKey,
            speciesName: speciesName,
            confidence: confidence,
            modelVersion: modelVersion,
            predictedSpeciesKey: predictedSpeciesKey,
            predictedSpeciesName: predictedSpeciesName,
            predictedConfidence: predictedConfidence,
            predictedClassIndex: predictedClassIndex,
            capturedAt: capturedAt,
            lengthCentimeters: lengthCentimeters,
            weightKilograms: weightKilograms,
            location: location,
            story: story,
            imageFileName: imageFileName,
            imageSHA256: imageSHA256,
            entrySource: entrySource
        )
    }
}

extension SavedFishCatch {
    static func lookup(_ id: String, in context: ModelContext) throws -> SavedFishCatch? {
        var request = FetchDescriptor<SavedFishCatch>(predicate: #Predicate { $0.clientRecordID == id })
        request.fetchLimit = 1
        return try context.fetch(request).first
    }
}

// All mutations of the photo namespace use this actor. No suspension between lookup and commit.
actor CatchWriter {
    static let shared = CatchWriter()

    func commit(_ input: CatchSubmission, bytes: Data?, contour: ContourIntent? = nil, in container: ModelContainer) throws -> (submitted: CatchSubmission, reused: Bool) {
        try CatchMetrics.measure("CatchCommit") {
            let context = ModelContext(container)
            context.autosaveEnabled = false
            if let existing = try SavedFishCatch.lookup(input.clientRecordID, in: context) {
                let prior = CatchSubmission.snapshot(existing)
                guard input.sameAttempt(as: prior) else { throw CocoaError(.fileWriteFileExists) }
                return (prior, true)
            }
            if let bytes, let digest = input.imageSHA256 {
                let name = try CatchPhotoStorage.save(bytes, clientRecordID: input.clientRecordID, digest: digest)
                guard name == input.imageFileName else { throw CocoaError(.fileWriteUnknown) }
            } else if bytes != nil || input.imageFileName != nil || input.imageSHA256 != nil {
                throw CocoaError(.fileReadCorruptFile)
            }
            let newRow = input.makeRecord()
            if let contour, input.entrySource == "recognition_candidate",
               contour.attempt == input.clientRecordID, contour.sha == input.imageSHA256,
               contour.photo == contour.session, !contour.work.isCancelled {
                newRow.contourAuthorization = contour.binding
            }
            context.insert(newRow)
            // A failed commit leaves a verified, unreferenced file for same-ID retry.
            try context.save()
            return (input, false)
        }
    }

    func readback(_ input: CatchSubmission, in container: ModelContainer) throws -> CatchSubmission {
        try CatchMetrics.measure("CatchReadback") {
            let context = ModelContext(container)
            guard let row = try SavedFishCatch.lookup(input.clientRecordID, in: context),
                  input == CatchSubmission.snapshot(row) else { throw CocoaError(.fileReadCorruptFile) }
            if let digest = row.imageSHA256 {
                guard let url = CatchPhotoStorage.fileURL(for: row.imageFileName) else {
                    throw CocoaError(.fileNoSuchFile)
                }
                _ = try CatchPhotoStorage.verify(url, digest: digest)
            }
            return input
        }
    }

    func delete(_ id: String, in container: ModelContainer) throws {
        let context = ModelContext(container)
        guard let row = try SavedFishCatch.lookup(id, in: context) else { return }
        let name = row.imageFileName
        context.delete(row)
        try context.save()
        guard name != nil else { return }
        var query = FetchDescriptor<SavedFishCatch>(predicate: #Predicate { $0.imageFileName == name })
        query.fetchLimit = 1
        if (try? ModelContext(container).fetch(query).isEmpty) == true {
            CatchPhotoStorage.remove(fileName: name)
        }
    }
}

extension CatchWriter {
    func reportContourFailure() {
        os_signpost(.event, log: CatchMetrics.log, name: "ContourPublishFailed")
    }

    func enroll(_ mask: FishContourCandidate, intent: ContourIntent, saved: CatchSubmission,
                in container: ModelContainer) throws {
        let context = ModelContext(container)
        context.autosaveEnabled = false
        let id = saved.clientRecordID
        guard !intent.work.isCancelled, id == intent.attempt, intent.sha == saved.imageSHA256,
              let row = try SavedFishCatch.lookup(id, in: context),
              row.contourAuthorization == intent.binding, row.contourRevision == nil,
              row.imageSHA256 == intent.sha, row.imageFileName == id + ".image",
              row.entrySource == "recognition_candidate",
              let url = CatchPhotoStorage.fileURL(for: row.imageFileName) else { return }
        _ = try CatchPhotoStorage.verify(url, digest: intent.sha)
        let maskSHA = SHA256.hash(data: mask.alpha).map { String(format: "%02x", $0) }.joined()
        let envelope = ContourEnvelope(schema: 1, owner: "local-device", record: id, client: id,
            version: FishContourCandidate.source, attempt: id, generation: intent.binding,
            sourceSHA: intent.sha, maskSHA: maskSHA, plan: mask.plan, width: mask.width,
            height: mask.height, alpha: mask.alpha, accepted: true, ambiguous: false)
        let data = try PropertyListEncoder().encode(envelope)
        let revision = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard ContourEnvelope.authorized(data, revision: revision, binding: intent.binding,
                                        id: id, sha: intent.sha) != nil else { throw CocoaError(.fileReadCorruptFile) }
        row.contourPayload = data
        row.contourRevision = revision
        try context.save()
        guard let confirmed = try SavedFishCatch.lookup(id, in: ModelContext(container)),
              confirmed.contourRevision == revision, confirmed.contourPayload == data
        else { throw CocoaError(.fileReadCorruptFile) }
        os_signpost(.event, log: CatchMetrics.log, name: "ContourPublished")
    }

    func loadContour(id: String, sha: String, revision: String, in container: ModelContainer) throws -> ContourEnvelope? {
        let context = ModelContext(container)
        guard let row = try SavedFishCatch.lookup(id, in: context), row.contourRevision == revision,
              row.imageSHA256 == sha, row.imageFileName == id + ".image",
              let binding = row.contourAuthorization, let payload = row.contourPayload else { return nil }
        return ContourEnvelope.authorized(payload, revision: revision, binding: binding, id: id, sha: sha)
    }
}
