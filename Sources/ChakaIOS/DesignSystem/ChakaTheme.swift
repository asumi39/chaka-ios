import ChakaIOSKit
import SwiftUI

/// V2-2d Obsidian Indigo design tokens matching `chaka-macos`, `chaka-windows`, and `chaka-android`.
enum ChakaTheme {
    // 3-tier dark surfaces (Level 0 canvas -> Level 1 surface -> Level 2 surfaceHover)
    static let canvas       = Color(hex: 0x0E1320)
    static let surface      = Color(hex: 0x161D2E)
    static let surfaceHover = Color(hex: 0x1E273C)

    // 3-tier WCAG AA ink ladder
    static let porcelain = Color(hex: 0xF4F7FC)
    static let muted     = Color(hex: 0xABB7CD)
    static let faint     = Color(hex: 0x808CA6)

    // Borders & dividers
    static let hairline       = porcelain.opacity(0.08)
    static let hairlineStrong = porcelain.opacity(0.16)
    static let barEmpty       = porcelain.opacity(0.09)
    static let barEmptyActive = porcelain.opacity(0.24)

    // Brand accents
    static let cobalt       = Color(hex: 0x4E77CE)
    static let cobaltBright = Color(hex: 0x6E96E8)
    static let cobaltSoft   = Color(hex: 0x4E77CE).opacity(0.14)
    static let glacier      = Color(hex: 0x41D1E0)
    static let glacierSoft  = Color(hex: 0x41D1E0).opacity(0.14)

    // Semantic status hues
    static let positive     = Color(hex: 0x3ECF8E)
    static let warning      = Color(hex: 0xF0B429)
    static let warningSoft  = Color(hex: 0xF0B429).opacity(0.14)
    static let slow         = Color(hex: 0xF0883E)
    static let danger       = Color(hex: 0xEF7A82)
    static let dangerSoft   = Color(hex: 0xEF7A82).opacity(0.14)

    // Spacing & geometry
    static let radiusCard: CGFloat    = 12
    static let radiusControl: CGFloat = 10
    static let radiusInner: CGFloat   = 7
    static let pageMargin: CGFloat    = 16
    static let sectionGap: CGFloat    = 12

    static func stateColor(for state: TrayState) -> Color {
        switch state {
        case .off:          return faint
        case .proxy:        return cobaltBright
        case .proxyTailnet: return glacier
        }
    }

    static func latencyColor(ms: Int) -> Color {
        switch LatencyTier.grade(ms: ms) {
        case .positive: return positive
        case .warning:  return warning
        case .slow:     return slow
        case .danger:   return danger
        }
    }
}

enum ChakaFont {
    static let display       = Font.system(size: 24, weight: .semibold)
    static let title         = Font.system(size: 18, weight: .semibold)
    static let headline      = Font.system(size: 15, weight: .semibold)
    static let kpi           = Font.system(size: 20, weight: .semibold)
    static let body          = Font.system(size: 13.5, weight: .regular)
    static let bodyStrong    = Font.system(size: 13.5, weight: .medium)
    static let meta          = Font.system(size: 12.5, weight: .regular)
    static let metaMedium    = Font.system(size: 12.5, weight: .medium)
    static let caption       = Font.system(size: 11.5, weight: .regular)
    static let captionStrong = Font.system(size: 11.5, weight: .semibold)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }
}
