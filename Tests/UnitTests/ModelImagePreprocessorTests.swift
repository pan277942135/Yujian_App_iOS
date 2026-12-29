import CryptoKit
import XCTest
@testable import YujianApp
import YujianDomain

final class ModelImagePreprocessorTests: XCTestCase {
    func testLicensedDecoderIdentity() throws {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "yellow_catfish_cc_by_3_0", withExtension: "jpg"))
        let image = try CanonicalRGBImage.decode(Data(contentsOf: url))
        let digest = SHA256.hash(data: Data(image.pixels)).map { String(format: "%02x", $0) }.joined()

        XCTAssertEqual(image.width, 960)
        XCTAssertEqual(image.height, 720)
        print("LICENSED_DECODE", image.decoderIdentity, digest)
        XCTAssertEqual(image.decoderIdentity, "libjpeg-turbo 3.2.1 RGB8")
        XCTAssertEqual(
            digest,
            "4fb3482c394422b5da51ef14a4a01fe8f220d9a1803091cb87c47887d9d865f9"
        )
    }

    func testPinnedDecoderBoundaries() {
        for edge in [2047, 2048, 2049] {
            for (w, h) in [(edge, 12), (12, edge)] {
                XCTAssertEqual(CanonicalRGBImage.usesPinnedDecoder(width: w, height: h, isJPEG: true), edge <= 2048)
            }
        }
        for (w, h) in [(4000, 3000), (8000, 6000), (0, 1)] {
            XCTAssertFalse(CanonicalRGBImage.usesPinnedDecoder(width: w, height: h, isJPEG: true))
        }
        XCTAssertFalse(CanonicalRGBImage.usesPinnedDecoder(width: 640, height: 480, isJPEG: false))
    }

    func testExifOrientationAppliesAllEightPixelMappings() {
        let values: [UInt8] = [1, 2, 3, 4, 5, 6]
        let source = CanonicalRGBImage(
            width: 2,
            height: 3,
            pixels: values.flatMap { [$0, $0, $0] }
        )
        let expected: [[UInt8]] = [
            [1, 2, 3, 4, 5, 6],
            [2, 1, 4, 3, 6, 5],
            [6, 5, 4, 3, 2, 1],
            [5, 6, 3, 4, 1, 2],
            [1, 3, 5, 2, 4, 6],
            [5, 3, 1, 6, 4, 2],
            [6, 4, 2, 5, 3, 1],
            [2, 4, 6, 1, 3, 5],
        ]

        for orientation in 1...8 {
            let upright = source.applyingExifOrientation(orientation)
            XCTAssertEqual(upright.pixels.count, expected[orientation - 1].count * 3)
            XCTAssertEqual(
                stride(from: 0, to: upright.pixels.count, by: 3).map { upright.pixels[$0] },
                expected[orientation - 1],
                "Unexpected EXIF orientation mapping for value \(orientation)"
            )
        }
    }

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
