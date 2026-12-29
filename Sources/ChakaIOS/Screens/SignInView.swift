import ChakaIOSKit
import SwiftUI

struct SignInView: View {
    @ObservedObject var store: AppStore
    let onOpenSettings: () -> Void

    @State private var linkInput = ""
    @FocusState private var isFieldFocused: Bool

    private var l10n: L10n { store.l10n }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button(action: onOpenSettings) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(ChakaTheme.muted)
                            .frame(width: 36, height: 36)
                    }
                    .accessibilityLabel(l10n.text(.settings))
                }
                .padding(.horizontal, ChakaTheme.pageMargin)
                .padding(.top, 6)

                ScrollView {
                    VStack(spacing: 20) {
                        Spacer(minLength: 24)

                        ChakanaEmblem(trayState: .off, size: 56)

                        VStack(spacing: 6) {
                            Text("Chaka")
                                .font(ChakaFont.display)
                                .foregroundStyle(ChakaTheme.porcelain)
                            Text(l10n.text(.signInSubtitle))
                                .font(ChakaFont.body)
                                .foregroundStyle(ChakaTheme.muted)
                                .multilineTextAlignment(.center)
                        }

                        if store.visibleError != nil || store.visibleUpdateBanner != nil {
                            PriorityBannerView(
                                l10n: l10n,
                                errorMessage: store.visibleError,
                                canRetryError: store.canRetryError,
                                onRetryError: { store.retryLastAction() },
                                onDismissError: { store.dismissError() },
                                visibleUpdate: store.visibleUpdateBanner,
                                onOpenUpdate: { store.openUpdatePage() },
                                onDismissUpdate: { store.dismissOptionalUpdate() }
                            )
                        }

                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text(l10n.text(.signInFieldLabel))
                                    .font(ChakaFont.captionStrong)
                                    .foregroundStyle(ChakaTheme.porcelain)
                                Spacer()
                                Button {
                                    if let clip = IOSPlatform.readClipboardText(), !clip.isEmpty {
                                        linkInput = clip
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "doc.on.clipboard")
                                            .font(.system(size: 12, weight: .medium))
                                        Text(l10n.text(.paste))
                                            .font(ChakaFont.captionStrong)
                                    }
                                    .foregroundStyle(ChakaTheme.cobaltBright)
                                }
                            }

                            HStack(spacing: 6) {
                                TextField(
                                    "",
                                    text: $linkInput,
                                    prompt: Text(l10n.text(.signInPlaceholder)).foregroundColor(ChakaTheme.faint)
                                )
                                .font(ChakaFont.meta)
                                .foregroundStyle(ChakaTheme.porcelain)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .keyboardType(.URL)
                                .submitLabel(.go)
                                .focused($isFieldFocused)
                                .onSubmit { submit() }

                                if !linkInput.isEmpty {
                                    Button {
                                        linkInput = ""
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 15))
                                            .foregroundStyle(ChakaTheme.faint)
                                    }
                                    .accessibilityLabel(l10n.text(.clearInput))
                                }
                            }
                            .padding(.horizontal, 12)
                            .frame(height: 44)
                            .background(
                                RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                                    .fill(ChakaTheme.canvas)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                                    .strokeBorder(isFieldFocused ? ChakaTheme.cobaltBright : ChakaTheme.hairlineStrong, lineWidth: 1)
                            )

                            Button(action: submit) {
                                ZStack {
                                    if store.isBusy {
                                        ProgressView().tint(ChakaTheme.porcelain)
                                    } else {
                                        Text(l10n.text(.continueAction))
                                            .font(ChakaFont.headline)
                                            .foregroundStyle(ChakaTheme.porcelain)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                                .background(
                                    RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                                        .fill(canSubmit ? ChakaTheme.cobalt : ChakaTheme.cobalt.opacity(0.35))
                                )
                            }
                            .disabled(!canSubmit)
                        }
                        .padding(16)
                        .background(
                            RoundedRectangle(cornerRadius: ChakaTheme.radiusCard)
                                .fill(ChakaTheme.surface)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: ChakaTheme.radiusCard)
                                .strokeBorder(ChakaTheme.hairline, lineWidth: 1)
                        )

                        Text(l10n.text(.signInInviteHint))
                            .font(ChakaFont.caption)
                            .foregroundStyle(ChakaTheme.faint)
                            .multilineTextAlignment(.center)

                        Spacer(minLength: 24)
                    }
                    .padding(.horizontal, ChakaTheme.pageMargin)
                }
            }
        }
    }

    private var canSubmit: Bool {
        !store.isBusy && !linkInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func submit() {
        guard canSubmit else { return }
        isFieldFocused = false
        store.bindAccount(linkInput)
    }
}
