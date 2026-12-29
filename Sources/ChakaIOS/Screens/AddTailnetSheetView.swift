import ChakaIOSKit
import SwiftUI

struct AddTailnetSheetView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var hostname = ""
    @State private var authKey = ""
    @State private var exitNode = ""
    @State private var acceptRoutes = true
    @State private var showAdvanced = false
    @State private var localError: String?
    @State private var pendingProfileID: String?

    private var l10n: L10n { store.l10n }
    private var pendingProfile: TailnetProfile? {
        guard let id = pendingProfileID else { return nil }
        return store.state?.tailnets.first { $0.id == id }
    }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    Text(l10n.text(.addTailnetTitle))
                        .font(ChakaFont.title)
                        .foregroundStyle(ChakaTheme.porcelain)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ChakaTheme.muted)
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(l10n.text(.cancel))
                }
                .padding(.horizontal, ChakaTheme.pageMargin)
                .padding(.top, 16)
                .padding(.bottom, 10)

                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let pendingID = pendingProfileID {
                            waitingCard(profileID: pendingID)
                        } else {
                            formCard
                        }
                    }
                    .padding(.horizontal, ChakaTheme.pageMargin)
                    .padding(.bottom, 20)
                }
            }
        }
        .onChange(of: pendingProfile?.status) { status in
            if status == "running" || pendingProfile?.active == true {
                dismiss()
            }
        }
    }

    private func waitingCard(profileID: String) -> some View {
        VStack(spacing: 14) {
            ProgressView()
                .tint(ChakaTheme.glacier)
                .scaleEffect(1.1)
            Text(l10n.text(.waitingForTailscaleSignIn))
                .font(ChakaFont.headline)
                .foregroundStyle(ChakaTheme.porcelain)
            Text(l10n.text(.waitingForTailscaleSignInBody))
                .font(ChakaFont.caption)
                .foregroundStyle(ChakaTheme.muted)
                .multilineTextAlignment(.center)

            if let authURL = pendingProfile?.authUrl, !authURL.isEmpty {
                HStack(spacing: 10) {
                    Button { IOSPlatform.openInSafari(authURL) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                            Text(l10n.text(.openBrowser))
                        }
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.cobalt))
                    }
                    Button { IOSPlatform.copyToClipboard(authURL) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "doc.on.doc")
                            Text(l10n.text(.copyLink))
                        }
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surfaceHover))
                    }
                }
            }

            Button {
                pendingProfileID = nil
                store.cancelTailnetLogin(id: profileID)
            } label: {
                Text(l10n.text(.cancelSignIn))
                    .font(ChakaFont.captionStrong)
                    .foregroundStyle(ChakaTheme.danger)
            }
            .padding(.top, 4)
        }
        .padding(18)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).fill(ChakaTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).strokeBorder(ChakaTheme.hairlineStrong, lineWidth: 1))
    }

    private var formCard: some View {
        let usingKey = !authKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return VStack(alignment: .leading, spacing: 12) {
            Text(l10n.text(.tailnetOAuthSubtitle))
                .font(ChakaFont.caption)
                .foregroundStyle(ChakaTheme.muted)

            if let err = localError, !err.isEmpty {
                Text(err)
                    .font(ChakaFont.caption)
                    .foregroundStyle(ChakaTheme.danger)
            }

            textField(label: l10n.text(.fieldName), placeholder: l10n.text(.fieldNameOptionalPlaceholder), text: $name)

            Button {
                withAnimation(.easeInOut(duration: 0.18)) { showAdvanced.toggle() }
            } label: {
                HStack {
                    Text(l10n.text(.advancedOptions))
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(ChakaTheme.cobaltBright)
                    Spacer()
                    Image(systemName: showAdvanced ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ChakaTheme.cobaltBright)
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.plain)

            if showAdvanced {
                VStack(spacing: 10) {
                    textField(label: l10n.text(.fieldHostname), placeholder: l10n.text(.fieldHostnamePlaceholder), text: $hostname)
                    textField(label: l10n.text(.fieldAuthKey), placeholder: l10n.text(.fieldAuthKeyPlaceholder), text: $authKey)
                    textField(label: l10n.text(.fieldExitNode), placeholder: l10n.text(.fieldExitNodePlaceholder), text: $exitNode)
                    Toggle(l10n.text(.acceptSubnetRoutes), isOn: $acceptRoutes)
                        .font(ChakaFont.body)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .tint(ChakaTheme.cobalt)
                }
            }

            Button {
                submit(usingKey: usingKey)
            } label: {
                ZStack {
                    if store.isBusy {
                        ProgressView().tint(ChakaTheme.porcelain)
                    } else {
                        Text(l10n.text(usingKey ? .add : .signInWithTailscale))
                            .font(ChakaFont.headline)
                            .foregroundStyle(ChakaTheme.porcelain)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).fill(ChakaTheme.cobalt))
            }
            .disabled(store.isBusy)
            .padding(.top, 4)
        }
    }

    private func textField(label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(ChakaFont.captionStrong)
                .foregroundStyle(ChakaTheme.muted)
            TextField("", text: text, prompt: Text(placeholder).foregroundStyle(ChakaTheme.faint))
                .font(ChakaFont.meta)
                .foregroundStyle(ChakaTheme.porcelain)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .padding(.horizontal, 12)
                .frame(height: 42)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).fill(ChakaTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).strokeBorder(ChakaTheme.hairlineStrong, lineWidth: 1))
        }
    }

    private func submit(usingKey: Bool) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHost = hostname.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedKey = authKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedExit = exitNode.trimmingCharacters(in: .whitespacesAndNewlines)

        if usingKey {
            guard !trimmedName.isEmpty else {
                localError = l10n.text(.tailnetNameRequiredForKey)
                return
            }
            store.addEmbeddedTailnet(
                AddEmbeddedTailnetParams(
                    name: trimmedName,
                    hostname: trimmedHost.isEmpty ? nil : trimmedHost,
                    authKey: trimmedKey,
                    acceptRoutes: acceptRoutes,
                    exitNode: trimmedExit.isEmpty ? nil : trimmedExit
                )
            ) { ok in
                if ok { dismiss() }
            }
        } else {
            store.startTailnetLogin(
                StartTailnetLoginParams(
                    name: trimmedName.isEmpty ? nil : trimmedName,
                    hostname: trimmedHost.isEmpty ? nil : trimmedHost,
                    acceptRoutes: acceptRoutes,
                    exitNode: trimmedExit.isEmpty ? nil : trimmedExit
                )
            ) { prof in
                if let prof {
                    pendingProfileID = prof.id
                }
            }
        }
    }
}
