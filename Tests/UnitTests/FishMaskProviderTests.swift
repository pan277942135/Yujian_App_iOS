import CoreGraphics
import XCTest
@testable import YujianApp
import YujianDomain

final class FishMaskProviderTests: XCTestCase {
    func testExifOrientationMapsEncodedSizeToUprightSize() {
        for orientation in 1...4 {
            XCTAssertEqual(
                FishMaskCoordinateMapper.uprightPixelSize(encodedWidth: 4032, encodedHeight: 3024, exifOrientation: orientation)?.width,
                4032
            )
            XCTAssertEqual(
                FishMaskCoordinateMapper.uprightPixelSize(encodedWidth: 4032, encodedHeight: 3024, exifOrientation: orientation)?.height,
                3024
            )
        }
        for orientation in 5...8 {
            XCTAssertEqual(
                FishMaskCoordinateMapper.uprightPixelSize(encodedWidth: 4032, encodedHeight: 3024, exifOrientation: orientation)?.width,
                3024
            )
            XCTAssertEqual(
                FishMaskCoordinateMapper.uprightPixelSize(encodedWidth: 4032, encodedHeight: 3024, exifOrientation: orientation)?.height,
                4032
            )
        }
        XCTAssertNil(FishMaskCoordinateMapper.uprightPixelSize(encodedWidth: 10, encodedHeight: 10, exifOrientation: 9))
    }

    func testDetectorBoxMapsToTopLeftOriginalImagePixelRect() {
        let box = NormalizedFishBox(x1: 0.125, y1: 0.25, x2: 0.5, y2: 0.75)

        let pixels = FishMaskCoordinateMapper.pixelRect(for: box, width: 80, height: 40)

        XCTAssertEqual(pixels, FishMaskPixelRect(left: 10, top: 10, right: 40, bottom: 30))
        XCTAssertEqual(pixels?.area, 600)
        XCTAssertNil(FishMaskCoordinateMapper.pixelRect(
            for: NormalizedFishBox(x1: -0.1, y1: 0, x2: 0.5, y2: 0.5),
            width: 80,
            height: 40
        ))
    }

    func testQualityGateIsOnlyADiagnosticGeometryScreen() {
        let acceptedMetrics = FishMaskMeasurements(
            foregroundPixelCount: 1_000,
            foregroundAreaRatio: 0.12,
            bboxIntersectionOverUnion: 0.32,
            detectorBoxCoverage: 0.58,
            foregroundWithinDetectorBoxShare: 0.82,
            bounds: NormalizedFishBox(x1: 0.2, y1: 0.2, x2: 0.8, y2: 0.8)
        )
        XCTAssertEqual(FishMaskQualityGate.evaluate(acceptedMetrics).status, .diagnosticChecksPassed)

        let rejectedMetrics = FishMaskMeasurements(
            foregroundPixelCount: 0,
            foregroundAreaRatio: 0,
            bboxIntersectionOverUnion: 0,
            detectorBoxCoverage: 0,
            foregroundWithinDetectorBoxShare: 0,
            bounds: nil
        )
        XCTAssertEqual(FishMaskQualityGate.evaluate(rejectedMetrics).status, .rejected)
        XCTAssertEqual(FishMaskQualityGate.evaluate(rejectedMetrics).failureCode, "EMPTY_MASK")
    }

    func testVisionKitSubjectBoundsMapThroughAspectFitIntoPhotoCoordinates() {
        let contentRect = VisionKitSubjectCoordinateMapper.aspectFitRect(
            imageSize: CGSize(width: 4, height: 2),
            in: CGSize(width: 400, height: 400)
        )
        XCTAssertEqual(contentRect, CGRect(x: 0, y: 100, width: 400, height: 200))

        let normalized = VisionKitSubjectCoordinateMapper.normalizedPhotoRect(
            subjectBounds: CGRect(x: 100, y: 150, width: 200, height: 100),
            imageContentRect: contentRect
        )
        XCTAssertEqual(normalized, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))
    }

    func testVisionKitAutomaticAssociationIsOneToOneAndReportsAmbiguity() {
        let box = NormalizedFishBox(x1: 0.2, y1: 0.2, x2: 0.8, y2: 0.8)
        let unique = VisionKitSubjectAssociator.associate(
            subjects: [(index: 7, normalizedBounds: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5))],
            detectorBoxes: [box]
        )
        XCTAssertEqual(unique.status, "GEOMETRY_MATCHED_AUTOMATIC_SELECTION_UNVALIDATED")
        XCTAssertEqual(unique.selectedSubjectIndices, [7])
        XCTAssertFalse(unique.productionAssociationAdmitted)

        let ambiguous = VisionKitSubjectAssociator.associate(
            subjects: [
                (index: 0, normalizedBounds: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)),
                (index: 1, normalizedBounds: CGRect(x: 0.26, y: 0.25, width: 0.5, height: 0.5))
            ],
            detectorBoxes: [box]
        )
        XCTAssertEqual(ambiguous.status, "AMBIGUOUS")
        XCTAssertTrue(ambiguous.selectedSubjectIndices.isEmpty)
    }
}
