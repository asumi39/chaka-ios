import XCTest
@testable import ChakaIOSKit

final class LocalizationTests: XCTestCase {
    func testAllLocalesHaveCompleteKeySetParity() {
        let expected = Set(L10n.Key.allCases)
        for locale in ResolvedLocale.allCases {
            let table = L10n.table(for: locale)
            XCTAssertEqual(Set(table.keys), expected, "Key mismatch for \(locale.rawValue)")
            for (key, value) in table {
                XCTAssertFalse(
                    value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    "Empty value for \(locale.rawValue)/\(key.rawValue)"
                )
            }
        }
    }

    func testSystemLocaleResolution() {
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh-TW"]), .zhHant)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh-Hant-HK"]), .zhHant)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh_MO"]), .zhHant)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh-CN"]), .zhHans)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh-Hans-SG"]), .zhHans)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["zh"]), .zhHans)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["en-US"]), .en)
        XCTAssertEqual(AppLanguage.system.resolve(preferredLanguages: ["ja-JP"]), .en)
    }

    func testFormattingAndLabels() {
        let en = L10n(locale: .en)
        XCTAssertEqual(en.format(.expiresPrefix, "2026-12-31"), "Expires 2026-12-31")
        XCTAssertEqual(en.groupLabel(id: "jp_residential", fallback: "fallback"), "Japan Residential")
        XCTAssertEqual(en.compactTag("relay"), "Relay")
        XCTAssertEqual(AppLanguage.en.nativeLabel(in: .zhHans), "English")
        XCTAssertEqual(AppLanguage.zhHans.nativeLabel(in: .en), "简体中文")
        XCTAssertEqual(AppLanguage.zhHant.nativeLabel(in: .en), "繁體中文")
    }
}
