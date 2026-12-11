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

    func testWeakDetectionIsUncertainAndNeverClassifierEligible() {
        let detection = FishDetection(
            confidence: 0.28,
            box: NormalizedFishBox(x1: 0.2, y1: 0.2, x2: 0.8, y2: 0.8)
        )

        let result = FishDetectionQualityGate.assess([detection])

        XCTAssertEqual(result.status, .uncertain)
        XCTAssertFalse(result.isClassifierEligible)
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
}
