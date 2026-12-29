import XCTest
@testable import ChakaIOSKit

final class IOSPreferencesTests: XCTestCase {
    private func makeDefaults() -> UserDefaults {
        let suiteName = "xyz.asumi.chaka.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return defaults
    }

    func testPostSignInConnectOnDemandDefaults() {
        let prefs = IOSPreferences(defaults: makeDefaults())
        XCTAssertFalse(prefs.hasExplicitConnectOnDemand)
        XCTAssertFalse(prefs.isConnectOnDemandEnabled(hasBoundAccount: false))
        XCTAssertFalse(prefs.isConnectOnDemandEnabled(hasBoundAccount: true))

        prefs.enablePostSignInDefaultsIfUnset()
        XCTAssertTrue(prefs.hasExplicitConnectOnDemand)
        XCTAssertTrue(prefs.isConnectOnDemandEnabled(hasBoundAccount: true))

        // Explicit opt-out survives subsequent sign-ins.
        prefs.connectOnDemand = false
        prefs.enablePostSignInDefaultsIfUnset()
        XCTAssertFalse(prefs.isConnectOnDemandEnabled(hasBoundAccount: true))
    }

    func testLanguageAndDismissedAnnouncementsPersist() {
        let prefs = IOSPreferences(defaults: makeDefaults())
        prefs.language = .zhHant
        XCTAssertEqual(prefs.language, .zhHant)

        prefs.markAnnouncementDismissed("ann-1")
        XCTAssertTrue(prefs.dismissedAnnouncements.contains("ann-1"))
    }
}
