import Foundation

/// Persists iOS client preferences using tri-state startup semantics matching macOS/Windows/Android:
/// Connect on Demand stays off before sign-in, auto-enables once after the first successful
/// sign-in when unset, and always honors explicit user toggles.
public final class IOSPreferences {
    public static let languageKey = "chaka.language"
    public static let connectOnDemandKey = "chaka.connectOnDemand"
    public static let dismissedUpdateVersionKey = "chaka.dismissedUpdateVersion"
    public static let dismissedAnnouncementsKey = "chaka.dismissedAnnouncements"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func makeShared(appGroupID: String = TunnelIPC.resolveAppGroupID()) -> IOSPreferences {
        let suite = UserDefaults(suiteName: appGroupID) ?? .standard
        return IOSPreferences(defaults: suite)
    }

    public var language: AppLanguage {
        get {
            guard let raw = defaults.string(forKey: Self.languageKey) else { return .system }
            return AppLanguage(rawValue: raw) ?? .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: Self.languageKey)
        }
    }

    public var hasExplicitConnectOnDemand: Bool {
        defaults.object(forKey: Self.connectOnDemandKey) != nil
    }

    public var connectOnDemand: Bool? {
        get {
            guard defaults.object(forKey: Self.connectOnDemandKey) != nil else { return nil }
            return defaults.bool(forKey: Self.connectOnDemandKey)
        }
        set {
            if let newValue {
                defaults.set(newValue, forKey: Self.connectOnDemandKey)
            } else {
                defaults.removeObject(forKey: Self.connectOnDemandKey)
            }
        }
    }

    public func isConnectOnDemandEnabled(hasBoundAccount: Bool) -> Bool {
        guard hasBoundAccount else {
            return defaults.object(forKey: Self.connectOnDemandKey) != nil
                ? defaults.bool(forKey: Self.connectOnDemandKey)
                : false
        }
        if defaults.object(forKey: Self.connectOnDemandKey) != nil {
            return defaults.bool(forKey: Self.connectOnDemandKey)
        }
        return false
    }

    public func enablePostSignInDefaultsIfUnset() {
        if defaults.object(forKey: Self.connectOnDemandKey) == nil {
            defaults.set(true, forKey: Self.connectOnDemandKey)
        }
    }

    public var dismissedUpdateVersion: String? {
        get { defaults.string(forKey: Self.dismissedUpdateVersionKey) }
        set { defaults.set(newValue, forKey: Self.dismissedUpdateVersionKey) }
    }

    public var dismissedAnnouncements: Set<String> {
        get { Set(defaults.stringArray(forKey: Self.dismissedAnnouncementsKey) ?? []) }
        set { defaults.set(Array(newValue).sorted(), forKey: Self.dismissedAnnouncementsKey) }
    }

    public func markAnnouncementDismissed(_ id: String) {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var current = dismissedAnnouncements
        current.insert(trimmed)
        dismissedAnnouncements = current
    }
}
