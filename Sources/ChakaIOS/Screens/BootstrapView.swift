import ChakaIOSKit
import SwiftUI

struct BootstrapView: View {
    let l10n: L10n
    let isFailed: Bool
    let errorMessage: String?
    let onRetry: () -> Void

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 14) {
                ChakanaEmblem(trayState: isFailed ? .off : .proxy, size: 56)

                Text(l10n.text(isFailed ? .couldNotReachService : .startingChaka))
                    .font(ChakaFont.title)
                    .foregroundStyle(ChakaTheme.porcelain)
                    .multilineTextAlignment(.center)

                if isFailed {
                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(ChakaFont.caption)
                            .foregroundStyle(ChakaTheme.danger)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    Button(action: onRetry) {
                        Text(l10n.text(.retry))
                            .font(ChakaFont.bodyStrong)
                            .foregroundStyle(ChakaTheme.porcelain)
                            .padding(.horizontal, 22)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).fill(ChakaTheme.cobalt))
                    }
                    .padding(.top, 4)
                } else {
                    ProgressView()
                        .tint(ChakaTheme.cobaltBright)
                        .padding(.top, 2)
                }
            }
            .padding(24)
        }
    }
}
