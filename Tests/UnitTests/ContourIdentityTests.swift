import CryptoKit
import Foundation
import XCTest
@testable import YujianApp

final class ContourIdentityTests: XCTestCase {
    // A synthetic stencil for validation only. Never enrolled as capture evidence.
    func testIdentityAndCoverage() throws {
        let bytes = Data(repeating: 255, count: 32 * 32)
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let identity = MediaIdentity(owner: "local-device", record: "row", version: "v1",
                                     attempt: "a", generation: "g", plan: "p", maskSHA: hash)
        let original = ContourEnvelope(schema: 1, owner: "local-device", record: "row", client: "row",
                                       version: "v1", attempt: "a", generation: "g", sourceSHA: "photo",
                                       maskSHA: hash, plan: "p", width: 32, height: 32, alpha: bytes,
                                       accepted: true, ambiguous: false)
        XCTAssertTrue(original.valid(for: "row", sha: "photo", signature: identity))
        XCTAssertFalse(original.valid(for: "other", sha: "photo", signature: identity))
        XCTAssertFalse(original.valid(for: "row", sha: "other", signature: identity))
        let encoded = try JSONEncoder().encode(original)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        let invalid: [(String, Any)] = [
            ("schema", 2), ("accepted", false), ("ambiguous", true), ("width", 781), ("height", 31),
            ("owner", "other"), ("record", "other"), ("client", "other"), ("version", "v2"),
            ("attempt", "b"), ("generation", "old"), ("plan", "other"), ("maskSHA", "other"),
            ("alpha", Data(repeating: 0, count: bytes.count).base64EncodedString()),
            ("alpha", Data(repeating: 254, count: bytes.count).base64EncodedString())
        ]
        for (field, value) in invalid {
            var changed = fields
            changed[field] = value
            let data = try JSONSerialization.data(withJSONObject: changed)
            let contour = try JSONDecoder().decode(ContourEnvelope.self, from: data)
            XCTAssertFalse(contour.valid(for: "row", sha: "photo", signature: identity), field)
        }
    }
}
