import Foundation
import SafariServices
import UIKit

@MainActor
enum IOSPlatform {
    private static let obsidianCanvas = UIColor(red: 0x0E / 255.0, green: 0x13 / 255.0, blue: 0x20 / 255.0, alpha: 1.0)
    private static let cobaltBright = UIColor(red: 0x6E / 255.0, green: 0x96 / 255.0, blue: 0xE8 / 255.0, alpha: 1.0)

    static func isSafeHTTPSURL(_ raw: String?) -> URL? {
        guard let s = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !s.isEmpty,
              let url = URL(string: s),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false else {
            return nil
        }
        return url
    }

    static func openInSafari(_ rawURL: String?) {
        guard let url = isSafeHTTPSURL(rawURL) else { return }
        openInSafari(url)
    }

    static func openInSafari(_ url: URL) {
        guard url.scheme?.lowercased() == "https",
              let presenter = topViewController() else {
            UIApplication.shared.open(url)
            return
        }
        let safari = SFSafariViewController(url: url)
        safari.preferredBarTintColor = obsidianCanvas
        safari.preferredControlTintColor = cobaltBright
        safari.dismissButtonStyle = .done
        presenter.present(safari, animated: true)
    }

    static func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    static func copyToClipboard(_ text: String) {
        UIPasteboard.general.string = text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func readClipboardText() -> String? {
        UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func selectionHaptic() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func notificationHaptic(_ type: UINotificationFeedbackGenerator.FeedbackType) {
        UINotificationFeedbackGenerator().notificationOccurred(type)
    }

    private static func topViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .filter { $0.activationState == .foregroundActive }
        guard let root = scenes.first?.windows.first(where: { $0.isKeyWindow })?.rootViewController else {
            return nil
        }
        var current = root
        while let presented = current.presentedViewController {
            current = presented
        }
        return current
    }
}
