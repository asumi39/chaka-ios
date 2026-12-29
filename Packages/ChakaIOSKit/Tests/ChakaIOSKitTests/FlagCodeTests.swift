import XCTest
@testable import ChakaIOSKit

final class FlagCodeTests: XCTestCase {
    func testExtractsIsoCodesAndBuildsFlags() {
        XCTAssertEqual(FlagCode.extractIsoCode(regionFlag: "🇺🇸", region: "us_direct", nodeName: "node"), "US")
        XCTAssertEqual(FlagCode.extractIsoCode(regionFlag: nil, region: "jp_direct", nodeName: "node"), "JP")
        XCTAssertEqual(FlagCode.extractIsoCode(regionFlag: nil, region: "cf_relay", nodeName: "🇯🇵RS-Hysteria2"), "JP")
        XCTAssertNil(FlagCode.extractIsoCode(regionFlag: nil, region: "cf_relay", nodeName: "plain-node"))
        XCTAssertEqual(FlagCode.isoToFlagEmoji("jp"), "🇯🇵")
        XCTAssertEqual(FlagCode.isoToFlagEmoji("US"), "🇺🇸")
        XCTAssertNil(FlagCode.isoToFlagEmoji("123"))
    }
}
