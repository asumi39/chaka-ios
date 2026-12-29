import ChakaIOSKit
import SwiftUI

/// Single highest-priority inline banner: error > updateRequired > updateAvailable.
struct PriorityBannerView: View {
    let l10n: L10n
    let errorMessage: String?
    let canRetryError: Bool
    let onRetryError: () -> Void
    let onDismissError: () -> Void
    let visibleUpdate: UpdateInfo?
    let onOpenUpdate: () -> Void
    let onDismissUpdate: () -> Void

    var body: some View {
        if let err = errorMessage, !err.isEmpty {
            bannerShell(accent: ChakaTheme.danger, background: ChakaTheme.dangerSoft) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(ChakaTheme.danger)
                    Text(err)
                        .font(ChakaFont.caption)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if canRetryError {
                        pillButton(l10n.text(.retry), accent: ChakaTheme.danger, action: onRetryError)
                    }
                    Button(action: onDismissError) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ChakaTheme.muted)
                            .frame(width: 24, height: 24)
                    }
                    .accessibilityLabel(l10n.text(.dismissError))
                }
            }
        } else if let info = visibleUpdate {
            let isRequired = info.status == .updateRequired
            let accent = isRequired ? ChakaTheme.warning : ChakaTheme.cobaltBright
            let bg = isRequired ? ChakaTheme.warningSoft : ChakaTheme.cobaltSoft
            let targetLabel = isRequired
                ? (info.displayMinVersion.isEmpty ? info.displayLatestVersion : info.displayMinVersion)
                : info.displayLatestVersion
            let title = isRequired
                ? l10n.format(.updateRequiredTitle, targetLabel)
                : l10n.format(.updateAvailableTitle, targetLabel)

            bannerShell(accent: accent, background: bg) {
                HStack(spacing: 8) {
                    Image(systemName: isRequired ? "exclamationmark.triangle.fill" : "arrow.up.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(ChakaFont.captionStrong)
                            .foregroundStyle(ChakaTheme.porcelain)
                            .lineLimit(1)
                        if isRequired {
                            Text(l10n.text(.updateRequiredBody))
                                .font(ChakaFont.caption)
                                .foregroundStyle(ChakaTheme.muted)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if info.actionURL != nil {
                        pillButton(l10n.text(.openUpdatePage), accent: accent, action: onOpenUpdate)
                    }
                    if !isRequired {
                        Button(action: onDismissUpdate) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ChakaTheme.muted)
                                .frame(width: 24, height: 24)
                        }
                        .accessibilityLabel(l10n.text(.dismiss))
                    }
                }
            }
        }
    }

    private func bannerShell<Content: View>(
        accent: Color,
        background: Color,
        @ViewBuilder content: () -> Content
    ) -> some View {
        content()
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                    .fill(background)
            )
            .overlay(
                RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                    .strokeBorder(accent.opacity(0.3), lineWidth: 1)
            )
    }

    private func pillButton(_ text: String, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text)
                .font(ChakaFont.captionStrong)
                .foregroundStyle(ChakaTheme.porcelain)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: ChakaTheme.radiusInner)
                        .fill(accent.opacity(0.22))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: ChakaTheme.radiusInner)
                        .strokeBorder(accent.opacity(0.45), lineWidth: 1)
                )
        }
    }
}
