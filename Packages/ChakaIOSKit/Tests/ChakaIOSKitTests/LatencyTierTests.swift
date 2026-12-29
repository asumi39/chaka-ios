import XCTest
@testable import ChakaIOSKit

final class LatencyTierTests: XCTestCase {
    func testFourTierThresholds() {
        XCTAssertEqual(LatencyTier.grade(ms: 0), .positive)
        XCTAssertEqual(LatencyTier.grade(ms: 299), .positive)
        XCTAssertEqual(LatencyTier.colorHex(ms: 120), "#3ECF8E")

        XCTAssertEqual(LatencyTier.grade(ms: 300), .warning)
        XCTAssertEqual(LatencyTier.grade(ms: 699), .warning)
        XCTAssertEqual(LatencyTier.colorHex(ms: 450), "#F0B429")

        XCTAssertEqual(LatencyTier.grade(ms: 700), .slow)
        XCTAssertEqual(LatencyTier.grade(ms: 1199), .slow)
        XCTAssertEqual(LatencyTier.colorHex(ms: 900), "#F0883E")

        XCTAssertEqual(LatencyTier.grade(ms: 1200), .danger)
        XCTAssertEqual(LatencyTier.grade(ms: -1), .danger)
        XCTAssertEqual(LatencyTier.colorHex(ms: -1), "#EF7A82")
    }
}
