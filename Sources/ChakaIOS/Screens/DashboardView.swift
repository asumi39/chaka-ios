import ChakaIOSKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var store: AppStore
    let onOpenSettings: () -> Void
    let onOpenAddTailnet: () -> Void

    @State private var tailnetToRemove: TailnetProfile?

    private var l10n: L10n { store.l10n }
    private var stateAccent: Color { ChakaTheme.stateColor(for: store.trayState) }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                headerBar

                ScrollView {
                    // spacing 0 + per-section bottom padding: node rows are
                    // direct LazyVStack children so only visible rows build.
                    // (Previously linesSection was ONE lazy item whose inner
                    // VStack eagerly built every node row on first frame.)
                    LazyVStack(spacing: 0) {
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
                            .padding(.bottom, ChakaTheme.sectionGap)
                        }

                        heroDeck.padding(.bottom, ChakaTheme.sectionGap)
                        quotaCard.padding(.bottom, ChakaTheme.sectionGap)
                        tailnetStrip.padding(.bottom, ChakaTheme.sectionGap)
                        linesHeader.padding(.bottom, 8)
                        linesRows
                    }
                    .padding(.horizontal, ChakaTheme.pageMargin)
                    .padding(.bottom, 16)
                }

                Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                footerBar
            }
        }
        .alert(
            l10n.format(.removeTailnetConfirmTitle, tailnetToRemove?.name ?? ""),
            isPresented: Binding(
                get: { tailnetToRemove != nil },
                set: { if !$0 { tailnetToRemove = nil } }
            )
        ) {
            Button(l10n.text(.cancel), role: .cancel) { tailnetToRemove = nil }
            Button(l10n.text(.remove), role: .destructive) {
                if let target = tailnetToRemove {
                    tailnetToRemove = nil
                    store.removeTailnet(id: target.id)
                }
            }
        } message: {
            Text(l10n.text(.removeTailnetConfirmBody))
        }
    }

    private var headerBar: some View {
        HStack(spacing: 10) {
            ChakanaEmblem(trayState: store.trayState, size: 24)
            Text("Chaka")
                .font(ChakaFont.title)
                .foregroundStyle(ChakaTheme.porcelain)

            if let code = store.state?.account.code, !code.isEmpty {
                Text(code)
                    .font(ChakaFont.caption.monospacedDigit())
                    .foregroundStyle(ChakaTheme.muted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surface))
                    .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onOpenSettings) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(ChakaTheme.muted)
                        .frame(width: 34, height: 34)
                    if store.hasUpdateAttention {
                        Circle()
                            .fill(store.updateInfo?.status == .updateRequired ? ChakaTheme.warning : ChakaTheme.cobaltBright)
                            .frame(width: 7, height: 7)
                            .offset(x: -5, y: 5)
                    }
                }
            }
            .accessibilityLabel(l10n.text(.settings))
        }
        .padding(.horizontal, ChakaTheme.pageMargin)
        .padding(.vertical, 10)
    }

    private var heroDeck: some View {
        let connected = store.isConnected
        let activeNode = store.state?.selectedNodeItem
        let activeDelay = store.activeLineDelay
        let statusTitle: String = {
            if store.isConnecting || (store.isBusy && !connected) {
                return l10n.text(.connecting)
            }
            return connected ? l10n.text(.connected) : l10n.text(.disconnected)
        }()
        let subtitle: String = {
            if connected, let node = activeNode {
                return node.flagEmoji.isEmpty ? node.displayTitle : "\(node.flagEmoji) \(node.displayTitle)"
            }
            return connected ? l10n.text(.protected) : l10n.text(.tapToConnect)
        }()

        return HStack(spacing: 12) {
            ChakanaEmblem(trayState: store.trayState, size: 42)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(connected ? stateAccent : ChakaTheme.faint)
                        .frame(width: 7, height: 7)
                    Text(statusTitle)
                        .font(ChakaFont.headline)
                        .foregroundStyle(connected ? ChakaTheme.porcelain : ChakaTheme.muted)
                        .lineLimit(1)
                    if connected, let d = activeDelay {
                        Text(d < 0 ? l10n.text(.timeout) : "\(d) ms")
                            .font(ChakaFont.captionStrong.monospacedDigit())
                            .foregroundStyle(ChakaTheme.latencyColor(ms: d))
                    }
                }
                Text(subtitle)
                    .font(ChakaFont.caption)
                    .foregroundStyle(connected ? ChakaTheme.muted : ChakaTheme.faint)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                store.toggleConnect()
            } label: {
                ZStack {
                    if store.isBusy || store.isConnecting {
                        ProgressView()
                            .tint(ChakaTheme.porcelain)
                            .scaleEffect(0.85)
                    } else {
                        Text(connected ? l10n.text(.disconnect) : l10n.text(.connect))
                            .font(ChakaFont.metaMedium)
                            .foregroundStyle(ChakaTheme.porcelain)
                    }
                }
                .padding(.horizontal, 16)
                .frame(minWidth: 84, minHeight: 38)
                .background(
                    RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                        .fill(connected ? ChakaTheme.surfaceHover : ChakaTheme.cobalt)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                        .strokeBorder(connected ? ChakaTheme.hairlineStrong : ChakaTheme.cobaltBright.opacity(0.45), lineWidth: 1)
                )
            }
            .disabled(store.isBusy)
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).fill(ChakaTheme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: ChakaTheme.radiusCard)
                .strokeBorder(connected ? stateAccent.opacity(0.35) : ChakaTheme.hairline, lineWidth: 1)
        )
    }

    private var quotaCard: some View {
        let account = store.state?.account ?? AccountInfo()
        let q = account.quota
        let totalLabel = q.isUnlimited ? l10n.text(.unlimited) : q.totalLabel
        let tint: Color = q.isOverQuota ? ChakaTheme.danger : ChakaTheme.cobaltBright

        return VStack(spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(q.usedLabel)
                    .font(ChakaFont.kpi.monospacedDigit())
                    .foregroundStyle(q.isOverQuota ? ChakaTheme.danger : ChakaTheme.porcelain)
                Text("/ \(totalLabel)")
                    .font(ChakaFont.meta.monospacedDigit())
                    .foregroundStyle(ChakaTheme.faint)
                if !q.isUnlimited {
                    Text(q.percentLabel)
                        .font(ChakaFont.captionStrong.monospacedDigit())
                        .foregroundStyle(tint)
                }
                Spacer()
                if let ago = relativeTimeShort(account.lastRefreshUnix) {
                    Text(ago)
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.faint)
                }
                Button {
                    store.refreshAccount()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ChakaTheme.muted)
                        .frame(width: 28, height: 28)
                }
                .disabled(store.isBusy)
                .accessibilityLabel(l10n.text(.refreshUsage))
            }

            if !q.isUnlimited {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(ChakaTheme.barEmpty)
                        Capsule()
                            .fill(tint)
                            .frame(width: q.usedBytes == 0 ? 0 : max(4, geo.size.width * q.fraction))
                    }
                }
                .frame(height: 4)
            }

            DailyActivityStrip(
                l10n: l10n,
                points: account.dailyTraffic ?? [],
                expiry: account.expiresAt,
                tint: tint
            )
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).fill(ChakaTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
    }

    private var tailnetStrip: some View {
        let profiles = store.state?.tailnets ?? []
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(l10n.text(.tailnet))
                    .font(ChakaFont.metaMedium)
                    .foregroundStyle(ChakaTheme.muted)
                if profiles.isEmpty {
                    Text(l10n.text(.tailnetNoneConnected))
                        .font(ChakaFont.caption)
                        .foregroundStyle(ChakaTheme.faint)
                }
                Spacer()
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(profiles) { profile in
                        let isActive = profile.id == store.state?.activeTailnetId && profile.active
                        let isPending = profile.status == "starting" || profile.status == "needs_auth"
                        let hasError = !(profile.error ?? "").isEmpty

                        Button {
                            store.switchTailnet(id: isActive ? nil : profile.id)
                        } label: {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(isActive ? ChakaTheme.glacier : (hasError ? ChakaTheme.danger : (isPending ? ChakaTheme.warning : ChakaTheme.faint)))
                                    .frame(width: 6, height: 6)
                                Text(profile.name)
                                    .font(ChakaFont.captionStrong)
                                    .foregroundStyle(isActive ? ChakaTheme.porcelain : ChakaTheme.muted)
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(isActive ? ChakaTheme.glacierSoft : ChakaTheme.surface))
                            .overlay(
                                RoundedRectangle(cornerRadius: ChakaTheme.radiusInner)
                                    .strokeBorder(
                                        isActive ? ChakaTheme.glacier.opacity(0.55) : (hasError ? ChakaTheme.danger.opacity(0.45) : (isPending ? ChakaTheme.warning.opacity(0.45) : ChakaTheme.hairline)),
                                        lineWidth: 1
                                    )
                            )
                        }
                        .disabled(store.isBusy)
                        .contextMenu {
                            if profile.status == "needs_auth", let auth = profile.authUrl, !auth.isEmpty {
                                Button(l10n.text(.authorizeInBrowser)) {
                                    IOSPlatform.openInSafari(auth)
                                }
                            }
                            if let ip = profile.ips?.first, !ip.isEmpty {
                                Button(l10n.format(.copyIPFormat, ip)) {
                                    IOSPlatform.copyToClipboard(ip)
                                }
                            }
                            if isPending {
                                Button(l10n.text(.cancelSignIn), role: .destructive) {
                                    store.cancelTailnetLogin(id: profile.id)
                                }
                            } else {
                                Button(l10n.text(.removeEllipsis), role: .destructive) {
                                    tailnetToRemove = profile
                                }
                            }
                        }
                    }

                    Button(action: onOpenAddTailnet) {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(ChakaTheme.cobaltBright)
                            Text(l10n.text(.add))
                                .font(ChakaFont.captionStrong)
                                .foregroundStyle(ChakaTheme.porcelain)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surface))
                        .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairlineStrong, lineWidth: 1))
                    }
                }
            }
        }
    }

    private var linesHeader: some View {
        HStack {
            Text(l10n.text(.lines))
                .font(ChakaFont.metaMedium)
                .foregroundStyle(ChakaTheme.muted)
            Spacer()
            Button {
                store.testDelays()
            } label: {
                HStack(spacing: 5) {
                    if store.isTestingDelays {
                        ProgressView()
                            .scaleEffect(0.7)
                            .tint(ChakaTheme.cobaltBright)
                    } else {
                        Image(systemName: "gauge.with.dots.needle.67percent")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(store.isConnected ? ChakaTheme.cobaltBright : ChakaTheme.faint)
                    }
                    Text(l10n.text(.ping))
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(store.isConnected ? ChakaTheme.porcelain : ChakaTheme.faint)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
            }
            .disabled(!store.isConnected || store.isTestingDelays)
        }
    }

    @ViewBuilder
    private var linesRows: some View {
        let groups = store.state?.groups ?? []
        if groups.isEmpty {
            VStack(spacing: 4) {
                Text(l10n.text(.noLinesAvailable))
                    .font(ChakaFont.bodyStrong)
                    .foregroundStyle(ChakaTheme.muted)
                Text(l10n.text(.refreshToSyncLines))
                    .font(ChakaFont.caption)
                    .foregroundStyle(ChakaTheme.faint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).fill(ChakaTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
        } else {
            ForEach(groups) { group in
                Text(l10n.groupLabel(id: group.id, fallback: group.label))
                    .font(ChakaFont.captionStrong)
                    .foregroundStyle(ChakaTheme.faint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
                    .padding(.bottom, 6)
                    .background(ChakaTheme.surface)
                    .clipShape(RoundedCornerShape(radius: ChakaTheme.radiusCard, corners: [.topLeft, .topRight]))
                    .overlay(
                        RoundedCornerShape(radius: ChakaTheme.radiusCard, corners: [.topLeft, .topRight])
                            .stroke(ChakaTheme.hairline, lineWidth: 1)
                    )

                ForEach(Array(group.nodes.enumerated()), id: \.element.id) { idx, node in
                    NodeRowView(
                        node: node,
                        isSelected: node.name == store.state?.selectedNode,
                        delayMs: store.delays[node.name] ?? node.delayMs,
                        tag: l10n.compactTag(node.compactTag),
                        timeoutLabel: l10n.text(.timeout),
                        copyLabel: l10n.text(.copyLineName),
                        showSeparator: idx > 0,
                        isLast: idx == group.nodes.count - 1,
                        onTap: { store.selectNode(node.name) }
                    )
                    .equatable()
                }
            }
        }
    }

    private var footerBar: some View {
        let mode = store.state?.mode ?? .rule
        return HStack {
            HStack(spacing: 2) {
                modeSegment(l10n.text(.smart), selected: mode == .rule) { store.setMode(.rule) }
                modeSegment(l10n.text(.global), selected: mode == .global) { store.setMode(.global) }
            }
            .padding(2)
            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surface))
            .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairline, lineWidth: 1))

            Spacer()

            HStack(spacing: 5) {
                Circle()
                    .fill(store.isConnected ? ChakaTheme.positive : ChakaTheme.faint)
                    .frame(width: 6, height: 6)
                Text(l10n.text(.vpn))
                    .font(ChakaFont.captionStrong)
                    .foregroundStyle(store.isConnected ? ChakaTheme.cobaltBright : ChakaTheme.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(store.isConnected ? ChakaTheme.cobaltSoft : ChakaTheme.surface))
            .overlay(
                RoundedRectangle(cornerRadius: ChakaTheme.radiusInner)
                    .strokeBorder(store.isConnected ? ChakaTheme.cobalt.opacity(0.4) : ChakaTheme.hairline, lineWidth: 1)
            )
        }
        .padding(.horizontal, ChakaTheme.pageMargin)
        .padding(.vertical, 10)
        .background(ChakaTheme.canvas)
    }

    private func modeSegment(_ label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            if !selected { action() }
        } label: {
            Text(label)
                .font(selected ? ChakaFont.captionStrong : ChakaFont.caption)
                .foregroundStyle(selected ? ChakaTheme.porcelain : ChakaTheme.faint)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 5).fill(selected ? ChakaTheme.surfaceHover : .clear))
        }
        .buttonStyle(.plain)
        .disabled(store.isBusy)
    }

    private func relativeTimeShort(_ unixSecs: Int64?) -> String? {
        guard let unixSecs, unixSecs > 0 else { return nil }
        let delta = max(0, Int64(Date().timeIntervalSince1970) - unixSecs)
        if delta < 60 { return "\(delta)s" }
        if delta < 3600 { return "\(delta / 60)m" }
        if delta < 86400 { return "\(delta / 3600)h" }
        return "\(delta / 86400)d"
    }
}

/// One node row. Equatable so a store-wide @Published change (poll, quota,
/// delays) does not rebuild rows whose inputs did not change.
private struct NodeRowView: View, Equatable {
    let node: NodeItem
    let isSelected: Bool
    let delayMs: Int?
    let tag: String?
    let timeoutLabel: String
    let copyLabel: String
    let showSeparator: Bool
    let isLast: Bool
    let onTap: () -> Void

    static func == (lhs: NodeRowView, rhs: NodeRowView) -> Bool {
        lhs.node == rhs.node
            && lhs.isSelected == rhs.isSelected
            && lhs.delayMs == rhs.delayMs
            && lhs.tag == rhs.tag
            && lhs.timeoutLabel == rhs.timeoutLabel
            && lhs.copyLabel == rhs.copyLabel
            && lhs.showSeparator == rhs.showSeparator
            && lhs.isLast == rhs.isLast
    }

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 0) {
                if showSeparator {
                    Rectangle()
                        .fill(ChakaTheme.hairline)
                        .frame(height: 1)
                        .padding(.horizontal, 12)
                }
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(isSelected ? ChakaTheme.cobaltBright : .clear)
                        .frame(width: 3, height: 22)

                    if !node.flagEmoji.isEmpty {
                        Text(node.flagEmoji).font(.system(size: 15))
                    } else {
                        Image(systemName: "globe")
                            .font(.system(size: 13))
                            .foregroundStyle(ChakaTheme.faint)
                    }

                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text(node.displayTitle)
                                .font(ChakaFont.bodyStrong)
                                .foregroundStyle(isSelected ? ChakaTheme.porcelain : ChakaTheme.porcelain.opacity(0.9))
                                .lineLimit(1)
                            if node.isEncrypted {
                                Image(systemName: "lock.shield")
                                    .font(.system(size: 11))
                                    .foregroundStyle(ChakaTheme.cobaltBright)
                            }
                            if let tag, !tag.isEmpty {
                                Text(tag)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(ChakaTheme.muted)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(ChakaTheme.surfaceHover))
                            }
                        }
                        let sub = node.cleanSubtitle
                        if !sub.isEmpty {
                            Text(sub)
                                .font(ChakaFont.caption)
                                .foregroundStyle(ChakaTheme.faint)
                                .lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    if let d = delayMs, d != 0 {
                        Text(d < 0 ? timeoutLabel : "\(d)ms")
                            .font(ChakaFont.captionStrong.monospacedDigit())
                            .foregroundStyle(ChakaTheme.latencyColor(ms: d))
                    }

                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(ChakaTheme.cobaltBright)
                    }
                }
                .padding(.trailing, 12)
                .padding(.vertical, 10)
            }
            .background(isSelected ? ChakaTheme.cobaltSoft : ChakaTheme.surface)
        }
        .buttonStyle(.plain)
        .background(ChakaTheme.surface)
        .clipShape(RoundedCornerShape(radius: isLast ? ChakaTheme.radiusCard : 0, corners: [.bottomLeft, .bottomRight]))
        .padding(.bottom, isLast ? ChakaTheme.sectionGap : 0)
        .contextMenu {
            Button(copyLabel) {
                IOSPlatform.copyToClipboard(node.name)
            }
        }
    }
}

private struct RoundedCornerShape: Shape {
    var radius: CGFloat
    var corners: UIRectCorner

    func path(in rect: CGRect) -> Path {
        Path(UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        ).cgPath)
    }
}
