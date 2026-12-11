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
}
