import Foundation

/// Calibrated 4-tier latency grading matching macOS `ChakaTheme.latencyColor(ms:)`,
/// Windows `LatencyTier.cs`, and Android `LatencyTier.kt`.
public enum LatencyGrade: String, CaseIterable, Sendable {
    case positive
    case warning
    case slow
    case danger
}

public enum LatencyTier {
    public static let positiveHex = "#3ECF8E"
    public static let warningHex  = "#F0B429"
    public static let slowHex     = "#F0883E"
    public static let dangerHex   = "#EF7A82"

    public static func grade(ms: Int) -> LatencyGrade {
        if ms < 0 { return .danger }
        if ms < 300 { return .positive }
        if ms < 700 { return .warning }
        if ms < 1200 { return .slow }
        return .danger
    }

    public static func colorHex(ms: Int) -> String {
        switch grade(ms: ms) {
        case .positive: return positiveHex
        case .warning:  return warningHex
        case .slow:     return slowHex
        case .danger:   return dangerHex
        }
    }
}
