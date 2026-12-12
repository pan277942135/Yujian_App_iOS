import XCTest
@testable import YujianDomain

final class RecognitionContractsTests: XCTestCase {
    func testClassMapPreservesTheFifteenModelIndexes() throws {
        let document = try FishClassCatalog.load()
        let classes = try document.validatedClasses()

        XCTAssertEqual(document.datasetVersion, "DS_M1_v1.1")
        XCTAssertEqual(classes.count, 15)
        XCTAssertEqual(classes.first?.speciesKey, "bighead_carp")
        XCTAssertEqual(classes.last?.speciesKey, "yellow_catfish")
        XCTAssertEqual(Set(classes.map(\.speciesKey)).count, 15)
    }

    func testTopKUsesProbabilityRankInsteadOfClassIndex() throws {
        let classes = try FishClassCatalog.load().validatedClasses()
        var logits = Array(repeating: Float(-8), count: 15)
        logits[8] = 9
        logits[4] = 4
        logits[0] = 2

        let predictions = try ClassifierPredictionRanking.topK(logits: logits, classes: classes)

        XCTAssertEqual(predictions.map(\.classIndex), [8, 4, 0])
        XCTAssertEqual(predictions.map(\.speciesKey), [classes[8].speciesKey, classes[4].speciesKey, classes[0].speciesKey])
        XCTAssertGreaterThan(predictions[0].confidence, predictions[1].confidence)
        XCTAssertGreaterThan(predictions[1].confidence, predictions[2].confidence)
        XCTAssertEqual(classes.map(\.classIndex), Array(0..<15))
    }

    func testTopKRejectsNonFiniteLogits() throws {
        let classes = try FishClassCatalog.load().validatedClasses()
        var logits = Array(repeating: Float(0), count: 15)
        logits[0] = .nan

        XCTAssertThrowsError(try ClassifierPredictionRanking.topK(logits: logits, classes: classes)) {
            XCTAssertEqual($0 as? ClassifierPredictionRankingError, .invalidLogit)
        }
    }

    func testMonotonicDurationCanSurviveWallClockAdjustment() throws {
        let record = try RecognitionTimingRecord(
            sessionID: UUID(),
            attemptID: UUID(),
            imageID: "test-image",
            photoSHA256: String(repeating: "a", count: 64),
            modelVersion: "TEST_RUNTIME",
            stage: .detectorInference,
            startTime: Date(timeIntervalSince1970: 2),
            endTime: Date(timeIntervalSince1970: 1),
            status: .success,
            durationMilliseconds: 5.25
        )

        XCTAssertEqual(record.durationMilliseconds, 5.25)
    }

    func testEvidenceArchiveContainsTheAttemptPayloadAndValidZipRecords() throws {
        let manifest = Data(#"{"attempt_id":"attempt-42"}"#.utf8)
        let timings = Data("{\"stage\":\"CLASSIFIER_OUTPUT_READY\"}\n".utf8)
        let archive = try RecognitionEvidenceArchive.make(files: [
            RecognitionEvidenceFile(path: "manifest.json", contents: manifest),
            RecognitionEvidenceFile(path: "recognition_timing.jsonl", contents: timings)
        ])

        XCTAssertEqual(littleEndianUInt32(archive, at: 0), 0x0403_4b50)
        let pathLength = Int(littleEndianUInt16(archive, at: 26))
        let extraLength = Int(littleEndianUInt16(archive, at: 28))
        let payloadOffset = 30 + pathLength + extraLength
        let payloadLength = Int(littleEndianUInt32(archive, at: 18))
        let payload = Data(archive[payloadOffset..<(payloadOffset + payloadLength)])

        XCTAssertEqual(String(decoding: archive[30..<(30 + pathLength)], as: UTF8.self), "manifest.json")
        XCTAssertEqual(payload, manifest)
        XCTAssertEqual(littleEndianUInt32(archive, at: archive.count - 22), 0x0605_4b50)
        XCTAssertTrue(archive.range(of: Data("recognition_timing.jsonl".utf8)) != nil)
        XCTAssertTrue(archive.range(of: Data("CLASSIFIER_OUTPUT_READY".utf8)) != nil)
    }

    func testEvidenceArchiveRejectsUnsafeAndDuplicatePaths() throws {
        XCTAssertThrowsError(try RecognitionEvidenceArchive.make(files: [
            RecognitionEvidenceFile(path: "../photo.jpg", contents: Data([1]))
        ])) {
            XCTAssertEqual($0 as? RecognitionEvidenceArchiveError, .invalidPath)
        }
        XCTAssertThrowsError(try RecognitionEvidenceArchive.make(files: [
            RecognitionEvidenceFile(path: "manifest.json", contents: Data([1])),
            RecognitionEvidenceFile(path: "manifest.json", contents: Data([2]))
        ])) {
            XCTAssertEqual($0 as? RecognitionEvidenceArchiveError, .duplicatePath)
        }
    }

    func testQualityGateRequiresOneCompleteLargeFish() {
        let detection = FishDetection(
            confidence: 0.82,
            box: NormalizedFishBox(x1: 0.15, y1: 0.12, x2: 0.86, y2: 0.88)
        )

        let result = FishDetectionQualityGate.assess([detection])

        XCTAssertEqual(result.status, .ready)
        XCTAssertTrue(result.isClassifierEligible)
        XCTAssertNotNil(result.cropBox)
    }

    func testMultipleFishCannotPassTheSingleFishGate() {
        let first = FishDetection(
            confidence: 0.82,
            box: NormalizedFishBox(x1: 0.12, y1: 0.12, x2: 0.55, y2: 0.77)
        )
        let second = FishDetection(
            confidence: 0.66,
            box: NormalizedFishBox(x1: 0.48, y1: 0.14, x2: 0.91, y2: 0.82)
        )

        let result = FishDetectionQualityGate.assess([first, second])

        XCTAssertEqual(result.status, .multipleFish)
        XCTAssertFalse(result.isClassifierEligible)
        XCTAssertNil(result.cropBox)
    }

    func testWeakDetectionUsesWarningCropAndCanProceedToClassifier() {
        let detection = FishDetection(
            confidence: 0.28,
            box: NormalizedFishBox(x1: 0.2, y1: 0.2, x2: 0.8, y2: 0.8)
        )

        let result = FishDetectionQualityGate.assess([detection])

        XCTAssertEqual(result.status, .uncertain)
        XCTAssertTrue(result.isClassifierEligible)
        XCTAssertNotNil(result.cropBox)
    }

    func testIncompleteFishUsesWarningCropAndCanProceedToClassifier() {
        let detection = FishDetection(
            confidence: 0.82,
            box: NormalizedFishBox(x1: 0.005, y1: 0.12, x2: 0.62, y2: 0.88)
        )

        let result = FishDetectionQualityGate.assess([detection])

        XCTAssertEqual(result.status, .incompleteFish)
        XCTAssertTrue(result.isClassifierEligible)
        XCTAssertNotNil(result.cropBox)
    }

    func testTooSmallFishIsNotClassifierEligible() {
        let detection = FishDetection(
            confidence: 0.82,
            box: NormalizedFishBox(x1: 0.3, y1: 0.3, x2: 0.45, y2: 0.45)
        )

        let result = FishDetectionQualityGate.assess([detection])

        XCTAssertEqual(result.status, .fishTooSmall)
        XCTAssertFalse(result.isClassifierEligible)
        XCTAssertNil(result.cropBox)
    }

    func testPixelCropRoundsOutwardAndStaysInsideTheImage() {
        let box = NormalizedFishBox(x1: 0.101, y1: 0.201, x2: 0.803, y2: 0.904)

        let crop = box.pixelCrop(width: 100, height: 200)

        XCTAssertEqual(crop, PixelCrop(left: 10, top: 40, right: 81, bottom: 181))
    }

    func testYOLOXDecoderAppliesProductConfidenceAndReversesLetterboxScale() throws {
        let detections = try YOLOXDetectionDecoder.decode(
            rows: [[208, 100, 100, 50, 0.8, 0.5]],
            scale: 0.5,
            sourceWidth: 832,
            sourceHeight: 416
        )

        XCTAssertEqual(detections.count, 1)
        XCTAssertEqual(detections[0].confidence, 0.4, accuracy: 0.000_001)
        XCTAssertEqual(detections[0].box.x1, Float(316) / 832, accuracy: 0.000_001)
        XCTAssertEqual(detections[0].box.y1, Float(150) / 416, accuracy: 0.000_001)
        XCTAssertEqual(detections[0].box.x2, Float(516) / 832, accuracy: 0.000_001)
        XCTAssertEqual(detections[0].box.y2, Float(250) / 416, accuracy: 0.000_001)
    }

    func testYOLOXDecoderSuppressesOverlappingBoxesByConfidence() throws {
        let detections = try YOLOXDetectionDecoder.decode(
            rows: [
                [208, 208, 100, 100, 0.9, 1.0],
                [208, 208, 90, 90, 0.8, 1.0],
                [40, 40, 20, 20, 0.7, 1.0]
            ],
            scale: 1,
            sourceWidth: 416,
            sourceHeight: 416
        )

        XCTAssertEqual(detections.count, 2)
        XCTAssertEqual(detections.map(\.confidence), [0.9, 0.7])
    }

    func testYOLOXDecoderDropsWeakMalformedAndNonFiniteRows() throws {
        let detections = try YOLOXDetectionDecoder.decode(
            rows: [
                [208, 208, 100, 100, 0.1, 1.0],
                [208, 208, 100, 100, 0.9],
                [Float.nan, 208, 100, 100, 0.9, 1.0]
            ],
            scale: 1,
            sourceWidth: 416,
            sourceHeight: 416
        )

        XCTAssertTrue(detections.isEmpty)
    }

    func testYOLOXDecoderRejectsInvalidScaleAndNMSThreshold() {
        XCTAssertThrowsError(try YOLOXDetectionDecoder.decode(
            rows: [], scale: 0, sourceWidth: 416, sourceHeight: 416
        ))
        XCTAssertThrowsError(try YOLOXDetectionDecoder.decode(
            rows: [], scale: 1, sourceWidth: 416, sourceHeight: 416, nmsIoU: 1.1
        ))
    }

    func testDetectorRetriesRotationsOnlyAfterNoFish() {
        XCTAssertEqual(
            DetectorOrientationRetryPolicy.attempts(after: .noFish),
            [.original, .clockwise90, .counterclockwise90]
        )
        XCTAssertEqual(DetectorOrientationRetryPolicy.attempts(after: .ready), [.original])
        XCTAssertEqual(DetectorOrientationRetryPolicy.attempts(after: .uncertain), [.original])
    }

    func testDetectorOrientationBoxesMapBackToOriginalCoordinates() {
        let box = NormalizedFishBox(x1: 0.1, y1: 0.2, x2: 0.7, y2: 0.8)

        let clockwise = DetectorOrientationRetryPolicy.mapBoxToOriginal(box, from: .clockwise90)
        XCTAssertEqual(clockwise.x1, 0.2, accuracy: 0.000_001)
        XCTAssertEqual(clockwise.y1, 0.3, accuracy: 0.000_001)
        XCTAssertEqual(clockwise.x2, 0.8, accuracy: 0.000_001)
        XCTAssertEqual(clockwise.y2, 0.9, accuracy: 0.000_001)

        let counterclockwise = DetectorOrientationRetryPolicy.mapBoxToOriginal(
            box,
            from: .counterclockwise90
        )
        XCTAssertEqual(counterclockwise.x1, 0.2, accuracy: 0.000_001)
        XCTAssertEqual(counterclockwise.y1, 0.1, accuracy: 0.000_001)
        XCTAssertEqual(counterclockwise.x2, 0.8, accuracy: 0.000_001)
        XCTAssertEqual(counterclockwise.y2, 0.7, accuracy: 0.000_001)
    }

    func testTimingRecordRejectsInvalidHashAndNegativeDuration() throws {
        let start = Date(timeIntervalSince1970: 100)

        XCTAssertThrowsError(try timingRecord(
            hash: "not-a-sha256",
            start: start,
            end: start.addingTimeInterval(0.01)
        ))
        XCTAssertThrowsError(try timingRecord(
            start: start,
            end: start.addingTimeInterval(-0.01)
        ))
    }

    func testTimingRecordRequiresFailureCodeForNonSuccess() throws {
        let start = Date(timeIntervalSince1970: 100)

        XCTAssertThrowsError(try RecognitionTimingRecord(
            sessionID: UUID(),
            attemptID: UUID(),
            imageID: "image-1",
            photoSHA256: String(repeating: "a", count: 64),
            modelVersion: "DET_FISH_v0.3",
            stage: .detectorInference,
            startTime: start,
            endTime: start.addingTimeInterval(0.01),
            status: .failure
        ))
    }

    func testTimingRecorderAppendsConcurrentEventsAsSeparateJSONLines() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("YujianTimingTests-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("recognition.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let recorder = RecognitionTimingRecorder(fileURL: fileURL)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let records = try (0..<12).map { index in
            try RecognitionTimingRecord(
                sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                attemptID: UUID(),
                imageID: "image-\(index)",
                photoSHA256: String(repeating: "b", count: 64),
                modelVersion: "MODEL_CROP_M1_v0.2",
                stage: .classifierInference,
                startTime: start,
                endTime: start.addingTimeInterval(0.025),
                status: .success
            )
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for record in records {
                group.addTask { try await recorder.append(record) }
            }
            try await group.waitForAll()
        }

        let contents = try String(contentsOf: fileURL, encoding: .utf8)
        let lines = contents.split(whereSeparator: \.isNewline)
        XCTAssertEqual(lines.count, records.count)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let decoded = try lines.map { try decoder.decode(RecognitionTimingRecord.self, from: Data($0.utf8)) }
        XCTAssertEqual(Set(decoded.map(\.imageID)).count, records.count)
        XCTAssertTrue(decoded.allSatisfy { $0.sessionID == records[0].sessionID })
        XCTAssertTrue(decoded.allSatisfy { abs($0.durationMilliseconds - 25) < 0.001 })
    }

    func testTimingExportIncludesOnlyTheSelectedAttempt() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("YujianTimingExportTests-\(UUID().uuidString)", isDirectory: true)
        let fileURL = directory.appendingPathComponent("recognition.jsonl")
        defer { try? FileManager.default.removeItem(at: directory) }

        let recorder = RecognitionTimingRecorder(fileURL: fileURL)
        let selectedAttemptID = UUID()
        let otherAttemptID = UUID()
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        for (attemptID, imageID) in [(selectedAttemptID, "selected"), (otherAttemptID, "other")] {
            let record = try RecognitionTimingRecord(
                sessionID: UUID(),
                attemptID: attemptID,
                imageID: imageID,
                photoSHA256: String(repeating: "c", count: 64),
                modelVersion: "TEST_RUNTIME",
                stage: .detectorInference,
                startTime: start,
                endTime: start.addingTimeInterval(0.01),
                status: .success
            )
            try await recorder.append(record)
        }

        let data = try await recorder.jsonLines(forAttemptID: selectedAttemptID)
        let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
        XCTAssertEqual(lines.count, 1)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let record = try decoder.decode(RecognitionTimingRecord.self, from: Data(lines[0].utf8))
        XCTAssertEqual(record.attemptID, selectedAttemptID)
        XCTAssertEqual(record.imageID, "selected")
    }

    private func timingRecord(
        hash: String = String(repeating: "a", count: 64),
        start: Date,
        end: Date
    ) throws -> RecognitionTimingRecord {
        try RecognitionTimingRecord(
            sessionID: UUID(),
            attemptID: UUID(),
            imageID: "image-1",
            photoSHA256: hash,
            modelVersion: "DET_FISH_v0.3",
            stage: .detectorInference,
            startTime: start,
            endTime: end,
            status: .success
        )
    }

    private func littleEndianUInt16(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    private func littleEndianUInt32(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
