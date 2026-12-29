import ChakaIOSKit
import SwiftUI

/// Interactive 14-day daily usage bar chart matching macOS and Android.
/// Tap a bar to inspect that day's date and byte total; tap again to dismiss.
struct DailyActivityStrip: View {
    let l10n: L10n
    let points: [DailyTrafficPoint]
    let expiry: String?
    let tint: Color

    @State private var selectedIndex: Int?

    var body: some View {
        let peak = points.map { max(0, $0.totalBytes) }.max() ?? 0
        let slots = normalizedSlots(points)

        VStack(spacing: 5) {
            ZStack(alignment: .bottom) {
                Rectangle()
                    .fill(ChakaTheme.hairline)
                    .frame(height: 1)

                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(Array(slots.enumerated()), id: \.offset) { idx, point in
                        let bytes = max(0, point?.totalBytes ?? 0)
                        let ratio = peak > 0 ? CGFloat(Double(bytes) / Double(peak)) : 0
                        let barHeight = bytes > 0 ? max(3, 18 * ratio) : 2
                        let isSelected = selectedIndex == idx

                        Button {
                            selectedIndex = (selectedIndex == idx) ? nil : idx
                        } label: {
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: bytes > 0 ? 2 : 0)
                                    .fill(
                                        bytes > 0
                                            ? (isSelected ? tint : tint.opacity(0.72))
                                            : (isSelected ? ChakaTheme.barEmptyActive : ChakaTheme.barEmpty)
                                    )
                                    .frame(height: barHeight)
                            }
                            .frame(maxWidth: .infinity, maxHeight: 20)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 20)
            }
            .frame(height: 20)

            HStack {
                if let idx = selectedIndex {
                    if let point = slots[idx] {
                        HStack(spacing: 6) {
                            Text(shortDateLabel(point.day))
                                .font(ChakaFont.caption.monospacedDigit())
                                .foregroundStyle(ChakaTheme.faint)
                            Text(ByteFormat.human(point.totalBytes))
                                .font(ChakaFont.captionStrong.monospacedDigit())
                                .foregroundStyle(ChakaTheme.porcelain)
                        }
                    } else {
                        Text(l10n.text(.noData))
                            .font(ChakaFont.caption)
                            .foregroundStyle(ChakaTheme.muted)
                    }
                } else {
                    Text(expiry.flatMap { $0.isEmpty ? nil : l10n.format(.expiresPrefix, $0) } ?? l10n.text(.thisMonth))
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.faint)
                        .lineLimit(1)
                }

                Spacer()

                Text(peak > 0 ? l10n.format(.peakPrefix, ByteFormat.human(peak)) : l10n.text(.noUsageYet))
                    .font(ChakaFont.caption.monospacedDigit())
                    .foregroundStyle(ChakaTheme.faint)
                    .lineLimit(1)
            }
        }
    }

    private func normalizedSlots(_ raw: [DailyTrafficPoint]) -> [DailyTrafficPoint?] {
        let count = 14
        if raw.count >= count {
            return Array(raw.suffix(count)).map { Optional($0) }
        }
        return Array<DailyTrafficPoint?>(repeating: nil, count: count - raw.count) + raw.map { Optional($0) }
    }

    private func shortDateLabel(_ raw: String) -> String {
        let parts = raw.split(separator: "-")
        return parts.count == 3 ? "\(parts[1])-\(parts[2])" : raw
    }
}
