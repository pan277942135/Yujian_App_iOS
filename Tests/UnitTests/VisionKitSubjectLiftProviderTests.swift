import CoreGraphics
import XCTest
@testable import YujianApp

final class VisionKitSubjectLiftProviderTests: XCTestCase {
    func testAlphaStatisticsCountPixelsBoundsAndEightConnectedComponents() throws {
        let width = 5
        let height = 4
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let samples: [(x: Int, y: Int, alpha: UInt8)] = [
            (0, 0, 32),
            (1, 0, 255),
            (0, 1, 127),
            (4, 3, 255),
        ]
        for sample in samples {
            rgba[(sample.y * width + sample.x) * 4 + 3] = sample.alpha
        }

        let statistics = try VisionKitAlphaAnalyzer.analyzeRGBA(Data(rgba), width: width, height: height)

        XCTAssertEqual(statistics.width, width)
        XCTAssertEqual(statistics.height, height)
        XCTAssertEqual(statistics.nonTransparentPixelCount, 4)
        XCTAssertEqual(statistics.fullyOpaquePixelCount, 2)
        XCTAssertEqual(statistics.nonTransparentBounds, VisionKitAlphaBounds(minX: 0, minY: 0, maxX: 4, maxY: 3))
        XCTAssertEqual(statistics.connectedComponentCount8, 2)
        XCTAssertEqual(statistics.largestConnectedComponentPixelCount8, 3)
        XCTAssertEqual(statistics.connectivity, "8_CONNECTED_ALPHA_GREATER_THAN_ZERO")
    }

    func testEmptyAlphaReturnsNoBoundsAndNoComponents() throws {
        let statistics = try VisionKitAlphaAnalyzer.analyzeRGBA(
            Data(repeating: 0, count: 3 * 2 * 4),
            width: 3,
            height: 2
        )

        XCTAssertEqual(statistics.nonTransparentPixelCount, 0)
        XCTAssertNil(statistics.nonTransparentBounds)
        XCTAssertEqual(statistics.connectedComponentCount8, 0)
        XCTAssertEqual(statistics.largestConnectedComponentPixelCount8, 0)
    }

    func testAlphaAnalyzerRejectsIncorrectPixelBufferSize() {
        XCTAssertThrowsError(
            try VisionKitAlphaAnalyzer.analyzeRGBA(Data(repeating: 0, count: 8), width: 2, height: 2)
        )
    }

    func testOriginalMaskRestorationRefusesUnverifiedCropCoordinates() {
        let result = VisionKitAlphaMaskRestorer.restore(
            subjectAlpha: Data([0, 255, 0, 255]),
            subjectWidth: 2,
            subjectHeight: 2,
            sourceWidth: 8,
            sourceHeight: 6,
            subjectBoundsNormalizedTopLeft: CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.5)
        )

        XCTAssertEqual(result.status, "COORDINATE_MAPPING_UNVERIFIED")
        XCTAssertEqual(result.failureCode, "IMAGE_FOR_CROP_RELATIONSHIP_NOT_VERIFIED")
        XCTAssertNil(result.alphaMask)
        XCTAssertNil(result.transparentPNG)
    }

    func testOriginalMaskRestorationKeepsVerifiedFullCanvasAlphaAndTransparentPNG() throws {
        let alpha = Data([0, 64, 128, 255])
        let result = VisionKitAlphaMaskRestorer.restore(
            subjectAlpha: alpha,
            subjectWidth: 2,
            subjectHeight: 2,
            sourceWidth: 2,
            sourceHeight: 2,
            subjectBoundsNormalizedTopLeft: CGRect(x: 0, y: 0, width: 1, height: 1),
            fullCanvasAlignmentVerified: true
        )

        XCTAssertEqual(result.status, "RESTORED_DIAGNOSTIC_ONLY")
        XCTAssertEqual(result.coordinateMapping, "VERIFIED_FULL_CANVAS_PIXEL_ALIGNMENT")
        XCTAssertEqual(result.alphaMask, alpha)
        XCTAssertEqual(result.nonTransparentPixelCount, 3)
        XCTAssertEqual(result.nonTransparentBounds, VisionKitAlphaBounds(minX: 0, minY: 0, maxX: 1, maxY: 1))
        XCTAssertTrue(try XCTUnwrap(result.transparentPNG).starts(with: [0x89, 0x50, 0x4e, 0x47]))
    }
}
