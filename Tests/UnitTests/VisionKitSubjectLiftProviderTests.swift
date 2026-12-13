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
}
