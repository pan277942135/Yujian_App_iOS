import XCTest
@testable import YujianApp
import YujianDomain

final class ModelImagePreprocessorTests: XCTestCase {
    func testPillowBilinearResizeMatchesFrozenRGB8Reference() {
        let source = CanonicalRGBImage(
            width: 2,
            height: 2,
            pixels: [
                0, 10, 20, 100, 110, 120,
                200, 210, 220, 255, 245, 235,
            ]
        )

        let resized = source.pillowBilinearResized(width: 3, height: 3)

        XCTAssertEqual(resized.width, 3)
        XCTAssertEqual(resized.height, 3)
        XCTAssertEqual(
            resized.pixels,
            [
                0, 10, 20, 50, 60, 70, 100, 110, 120,
                100, 110, 120, 139, 144, 149, 178, 178, 178,
                200, 210, 220, 228, 228, 228, 255, 245, 235,
            ]
        )
    }

    func testClassifierCropUsesFloorCeilAndHalfOpenBounds() throws {
        let image = CanonicalRGBImage(
            width: 960,
            height: 720,
            pixels: [UInt8](repeating: 0, count: 960 * 720 * 3)
        )
        let expanded = NormalizedFishBox(x1: 0.2, y1: 0.25, x2: 0.8, y2: 0.75)
            .expanded(by: 0.15)

        let crop = try image.crop(to: expanded)

        XCTAssertEqual(crop.width, 750)
        XCTAssertEqual(crop.height, 469)
        XCTAssertEqual(crop.pixels.count, crop.width * crop.height * 3)
    }
}
