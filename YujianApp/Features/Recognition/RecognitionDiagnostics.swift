import Foundation
import YujianDomain

struct RecognitionTimingContext: Sendable {
    let sessionID: UUID
    let attemptID: UUID
    let imageID: String
    let photoSHA256: String

    init(sessionID: UUID, attemptID: UUID, imageID: String, photoSHA256: String) {
        self.sessionID = sessionID
        self.attemptID = attemptID
        self.imageID = imageID
        self.photoSHA256 = photoSHA256
    }

    init(attempt: RecognitionAttempt) {
        sessionID = attempt.sessionID
        attemptID = attempt.attemptID
        imageID = attempt.photo.imageID
        photoSHA256 = attempt.photo.imageSHA256
    }
}

enum RecognitionDiagnostics {
    private static let recorder: RecognitionTimingRecorder? = {
        guard let supportDirectory = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }
        let logURL = supportDirectory
            .appendingPathComponent("Yujian", isDirectory: true)
            .appendingPathComponent("Diagnostics", isDirectory: true)
            .appendingPathComponent("recognition-timing.jsonl", isDirectory: false)
        return RecognitionTimingRecorder(fileURL: logURL)
    }()

    static func record(
        context: RecognitionTimingContext,
        modelVersion: String,
        stage: RecognitionStage,
        startedAt: Date,
        endedAt: Date,
        status: RecognitionTimingStatus = .success,
        failureReason: RecognitionFailureReason? = nil
    ) async {
        guard let recorder,
              let record = try? RecognitionTimingRecord(
                sessionID: context.sessionID,
                attemptID: context.attemptID,
                imageID: context.imageID,
                photoSHA256: context.photoSHA256,
                modelVersion: modelVersion,
                stage: stage,
                startTime: startedAt,
                endTime: endedAt,
                status: status,
                failureReason: failureReason
              )
        else {
            return
        }

        // Diagnostics must not interrupt recognition or catch persistence.
        try? await recorder.append(record)
    }

    static func recordSkipped(
        context: RecognitionTimingContext,
        modelVersion: String,
        stage: RecognitionStage,
        reason: RecognitionFailureReason
    ) async {
        let now = Date()
        await record(
            context: context,
            modelVersion: modelVersion,
            stage: stage,
            startedAt: now,
            endedAt: now,
            status: .skipped,
            failureReason: reason
        )
    }
}
