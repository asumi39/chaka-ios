import Foundation

/// Extracts uppercase ISO 3166-1 alpha-2 country codes from Regional Indicator
/// flag emojis, structured region IDs, or node names, and converts ISO codes to flag emojis.
public enum FlagCode {
    private static let regionalIndicatorStart: UInt32 = 0x1F1E6
    private static let regionalIndicatorEnd: UInt32 = 0x1F1FF

    private static let nonCountryPrefixes: Set<String> = [
        "cf", "cdn", "other", "all", "auto", "direct", "global", "relay",
    ]

    public static func extractIsoCode(
        regionFlag: String?,
        region: String? = nil,
        nodeName: String? = nil
    ) -> String? {
        if let code = extractFromRegionalIndicators(regionFlag) { return code }
        if let code = extractFromRegionId(region) { return code }
        return extractFromRegionalIndicators(nodeName)
    }

    public static func isoToFlagEmoji(_ isoCode: String) -> String? {
        let code = isoCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let bytes = Array(code.utf8)
        guard bytes.count == 2,
              bytes[0] >= UInt8(ascii: "A"), bytes[0] <= UInt8(ascii: "Z"),
              bytes[1] >= UInt8(ascii: "A"), bytes[1] <= UInt8(ascii: "Z"),
              let first = UnicodeScalar(regionalIndicatorStart + UInt32(bytes[0] - UInt8(ascii: "A"))),
              let second = UnicodeScalar(regionalIndicatorStart + UInt32(bytes[1] - UInt8(ascii: "A"))) else {
            return nil
        }
        return String(first) + String(second)
    }

    private static func extractFromRegionalIndicators(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty else { return nil }
        var prev: UInt32?
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            if v >= regionalIndicatorStart && v <= regionalIndicatorEnd {
                if let p = prev,
                   let c1 = UnicodeScalar(UInt32(UInt8(ascii: "A")) + (p - regionalIndicatorStart)),
                   let c2 = UnicodeScalar(UInt32(UInt8(ascii: "A")) + (v - regionalIndicatorStart)) {
                    return String(c1) + String(c2)
                }
                prev = v
            } else {
                prev = nil
            }
        }
        return nil
    }

    private static func extractFromRegionId(_ region: String?) -> String? {
        guard let region else { return nil }
        let s = region.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let separators = CharacterSet(charactersIn: "_- ")
        guard let first = s.components(separatedBy: separators).first else { return nil }
        let bytes = Array(first.utf8)
        guard bytes.count == 2,
              isAsciiLetter(bytes[0]),
              isAsciiLetter(bytes[1]) else {
            return nil
        }
        if nonCountryPrefixes.contains(first.lowercased()) {
            return nil
        }
        return first.uppercased()
    }

    private static func isAsciiLetter(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z")) ||
            (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
    }
}
