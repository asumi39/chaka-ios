import ChakaIOSKit
import Darwin
import Foundation
import SwiftUI

struct SettingsSheetView: View {
    @ObservedObject var store: AppStore
    let onOpenAddTailnet: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var confirmSignOut = false
    @State private var tailnetToRemove: TailnetProfile?
    @State private var tunnelMetrics: TunnelMetrics?
    @State private var hostMetrics: (footprintMB: Double, cpuSeconds: Double, cpuPercent: Double?)?
    @State private var prevHostSample: (uptime: TimeInterval, cpuSeconds: Double)?
    @State private var hostDiag: HostTunnelDiagnostics?

    private var l10n: L10n { store.l10n }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    Text(l10n.text(.settings))
                        .font(ChakaFont.title)
                        .foregroundStyle(ChakaTheme.porcelain)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(ChakaTheme.muted)
                            .frame(width: 30, height: 30)
                    }
                    .accessibilityLabel(l10n.text(.done))
                }

                // 4-tab bar matching macOS/Windows/Android
                HStack(spacing: 2) {
                    tabButton(.general, .settingsTabGeneral)
                    tabButton(.network, .settingsTabNetwork)
                    tabButton(.updates, .settingsTabUpdates, badge: store.hasUpdateAttention)
                    tabButton(.account, .settingsTabAccount)
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).fill(ChakaTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).strokeBorder(ChakaTheme.hairline, lineWidth: 1))

                ScrollView {
                    VStack(spacing: 12) {
                        switch store.selectedSettingsTab {
                        case .general: generalTab
                        case .network: networkTab
                        case .updates: updatesTab
                        case .account: accountTab
                        }
                    }
                    .padding(.bottom, 16)
                }
            }
            .padding(.horizontal, ChakaTheme.pageMargin)
            .padding(.top, 16)
        }
        .alert(
            l10n.format(.signOutConfirmTitle, store.state?.account.displayName ?? "Chaka"),
            isPresented: $confirmSignOut
        ) {
            Button(l10n.text(.cancel), role: .cancel) {}
            Button(l10n.text(.signOut), role: .destructive) {
                store.signOut()
                dismiss()
            }
        } message: {
            Text(l10n.text(.signOutConfirmBody))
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

    private func tabButton(_ tab: SettingsTabID, _ key: L10n.Key, badge: Bool = false) -> some View {
        let active = store.selectedSettingsTab == tab
        return Button {
            store.selectedSettingsTab = tab
        } label: {
            HStack(spacing: 4) {
                Text(l10n.text(key))
                    .font(active ? ChakaFont.captionStrong : ChakaFont.caption)
                    .foregroundStyle(active ? ChakaTheme.porcelain : ChakaTheme.faint)
                    .lineLimit(1)
                if badge {
                    Circle()
                        .fill(store.updateInfo?.status == .updateRequired ? ChakaTheme.warning : ChakaTheme.cobaltBright)
                        .frame(width: 6, height: 6)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(active ? ChakaTheme.surfaceHover : .clear))
        }
        .buttonStyle(.plain)
    }

    private var generalTab: some View {
        VStack(spacing: 12) {
            settingsCard(title: l10n.text(.language)) {
                ForEach(Array(AppLanguage.allCases.enumerated()), id: \.element.id) { idx, lang in
                    if idx > 0 { Rectangle().fill(ChakaTheme.hairline).frame(height: 1) }
                    Button {
                        store.setLanguage(lang)
                    } label: {
                        HStack {
                            Text(lang.nativeLabel(in: store.locale))
                                .font(ChakaFont.body)
                                .foregroundStyle(ChakaTheme.porcelain)
                            Spacer()
                            if store.language == lang {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(ChakaTheme.cobaltBright)
                            }
                        }
                        .padding(.vertical, 10)
                    }
                    .buttonStyle(.plain)
                }
            }

            settingsCard(title: l10n.text(.startupSection)) {
                Toggle(isOn: Binding(
                    get: { store.connectOnDemand },
                    set: { store.setConnectOnDemand($0) }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(l10n.text(.connectOnDemand))
                            .font(ChakaFont.body)
                            .foregroundStyle(ChakaTheme.porcelain)
                        Text(l10n.text(.connectOnDemandSubtitle))
                            .font(ChakaFont.caption)
                            .foregroundStyle(ChakaTheme.faint)
                    }
                }
                .tint(ChakaTheme.cobalt)
            }
        }
    }

    private var networkTab: some View {
        let diag = store.lastDiag
        let tailnets = store.state?.tailnets ?? []

        return VStack(spacing: 12) {
            settingsCard(title: l10n.text(.connectionCheck)) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let diag {
                            if diag.ok {
                                let label = [diag.clientIp, diag.geo].compactMap { $0 }.joined(separator: " · ")
                                Text(label.isEmpty ? l10n.text(.connected) : label)
                                    .font(ChakaFont.bodyStrong.monospacedDigit())
                                    .foregroundStyle(ChakaTheme.porcelain)
                                Text("\(diag.rttMs) ms · \(l10n.text(diag.isExitIp ? .vpn : .direct))")
                                    .font(ChakaFont.caption.monospacedDigit())
                                    .foregroundStyle(ChakaTheme.latencyColor(ms: Int(diag.rttMs)))
                            } else {
                                Text(diag.errorMessage ?? l10n.text(.checkFailed))
                                    .font(ChakaFont.caption)
                                    .foregroundStyle(ChakaTheme.danger)
                            }
                        } else {
                            Text(l10n.text(.allAppRouting))
                                .font(ChakaFont.body)
                                .foregroundStyle(ChakaTheme.porcelain)
                        }
                    }
                    Spacer()
                    if let ip = diag?.clientIp, !ip.isEmpty {
                        Button { IOSPlatform.copyToClipboard(ip) } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.system(size: 13))
                                .foregroundStyle(ChakaTheme.muted)
                        }
                        .accessibilityLabel(l10n.text(.copyIP))
                    }
                    Button { store.runDiag() } label: {
                        Text(l10n.text(.check))
                            .font(ChakaFont.captionStrong)
                            .foregroundStyle(ChakaTheme.porcelain)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surfaceHover))
                    }
                    .disabled(store.isBusy)
                }

                Button {
                    IOSPlatform.openAppSettings()
                } label: {
                    Text(l10n.text(.vpnSettings))
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(ChakaTheme.cobaltBright)
                        .padding(.top, 8)
                }
            }

            settingsCard(title: "Tunnel metrics") {
                if let m = tunnelMetrics {
                    let mb = { (b: Int64) in String(format: "%.1f MB", Double(b) / 1_048_576) }
                    let cpuRate = m.cpuPercent.map { String(format: " (%.0f%%)", $0) } ?? ""
                    let gcRate = m.gcPerMin.map { String(format: " (%.0f/m)", $0) } ?? ""
                    Text("footprint \(mb(m.physFootprintBytes)) · peak \(mb(m.peakPhysFootprintBytes)) / 50 MB")
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.porcelain)
                    Text("cpu \(String(format: "%.1f", m.cpuSeconds))s\(cpuRate) · go heap \(mb(m.goHeapAllocBytes)) · GC \(m.goNumGC)\(gcRate) · goroutines \(m.goGoroutines)")
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.muted)
                    if let ip = m.tunInPackets, let op = m.tunOutPackets {
                        let ifaceLabel = m.utunName.map { "tun(\($0))" } ?? "tun"
                        let inRate = m.tunInPktsPerSec.map { String(format: " (%.1f/s)", $0) } ?? ""
                        let outRate = m.tunOutPktsPerSec.map { String(format: " (%.1f/s)", $0) } ?? ""
                        Text("\(ifaceLabel) pkts in \(ip)\(inRate) · out \(op)\(outRate) · conns \(m.connections ?? 0)")
                            .font(ChakaFont.caption.monospacedDigit())
                            .foregroundStyle(ChakaTheme.muted)
                        Text("tun bytes in \(mb(m.tunInBytes ?? 0)) · out \(mb(m.tunOutBytes ?? 0)) · proxy up \(mb(m.uploadBytes ?? 0)) · down \(mb(m.downloadBytes ?? 0))")
                            .font(ChakaFont.caption.monospacedDigit())
                            .foregroundStyle(ChakaTheme.muted)
                    }
                    if let msgCount = m.appMsgCount {
                        let msgRate = m.appMsgPerMin.map { String(format: " (%.0f/m)", $0) } ?? ""
                        Text("ext rpc \(msgCount)\(msgRate) · push \(m.snapshotPushCount ?? 0) · path \(m.pathReconcileCount ?? 0)")
                            .font(ChakaFont.caption.monospacedDigit())
                            .foregroundStyle(ChakaTheme.muted)
                    }
                    Text(Date(timeIntervalSince1970: TimeInterval(m.updatedAtUnix)).formatted(date: .omitted, time: .standard))
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.faint)
                } else {
                    Text("—")
                        .font(ChakaFont.caption)
                        .foregroundStyle(ChakaTheme.faint)
                }
                if let h = hostMetrics {
                    let hRate = h.cpuPercent.map { String(format: " (%.0f%%)", $0) } ?? ""
                    Text("host footprint \(String(format: "%.1f", h.footprintMB)) MB · cpu \(String(format: "%.1f", h.cpuSeconds))s\(hRate)")
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.muted)
                }
                if let d = hostDiag {
                    Text("host vpnEv \(d.statusDelivered) (dup \(d.statusDuplicates)/ign \(d.statusIgnored)) · prefs \(d.loadPrefsCalls)/\(d.savePrefsCalls) · rpc \(d.providerRPCCalls)")
                        .font(ChakaFont.caption.monospacedDigit())
                        .foregroundStyle(ChakaTheme.muted)
                }
            }
            .task {
                // Refresh every 5s while settings is open so cpu/packet/RPC
                // rates can be read off two consecutive samples.
                while !Task.isCancelled {
                    tunnelMetrics = TunnelIPC.loadTunnelMetrics(in: store.tunnelManager.dataDirectory)
                    let now = ProcessInfo.processInfo.systemUptime
                    let rawHost = Self.sampleHostMetrics()
                    let hostPct: Double? = {
                        guard let prev = prevHostSample else { return nil }
                        let dt = now - prev.uptime
                        guard dt >= 0.5 else { return nil }
                        return max(0, (rawHost.cpuSeconds - prev.cpuSeconds) / dt * 100.0)
                    }()
                    prevHostSample = (now, rawHost.cpuSeconds)
                    hostMetrics = (rawHost.footprintMB, rawHost.cpuSeconds, hostPct)
                    hostDiag = store.tunnelManager.hostDiagnostics()
                    try? await Task.sleep(nanoseconds: 5_000_000_000)
                }
            }

            settingsCard(title: l10n.text(.manageTailnets)) {
                if tailnets.isEmpty {
                    Text(l10n.text(.tailnetEmptySettings))
                        .font(ChakaFont.caption)
                        .foregroundStyle(ChakaTheme.faint)
                } else {
                    ForEach(Array(tailnets.enumerated()), id: \.element.id) { idx, prof in
                        if idx > 0 { Rectangle().fill(ChakaTheme.hairline).frame(height: 1) }
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(prof.name)
                                    .font(ChakaFont.bodyStrong)
                                    .foregroundStyle(ChakaTheme.porcelain)
                                let sub = prof.ips?.first ?? prof.status ?? ""
                                if !sub.isEmpty {
                                    Text(sub)
                                        .font(ChakaFont.caption.monospacedDigit())
                                        .foregroundStyle(ChakaTheme.faint)
                                }
                            }
                            Spacer()
                            Button {
                                tailnetToRemove = prof
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 14))
                                    .foregroundStyle(ChakaTheme.danger)
                            }
                            .accessibilityLabel(l10n.text(.remove))
                        }
                        .padding(.vertical, 6)
                    }
                }

                Button {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        onOpenAddTailnet()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "plus").foregroundStyle(ChakaTheme.cobaltBright)
                        Text(l10n.text(.addTailnetTitle)).foregroundStyle(ChakaTheme.porcelain)
                    }
                    .font(ChakaFont.captionStrong)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.canvas))
                    .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairlineStrong, lineWidth: 1))
                }
                .padding(.top, 8)
            }
        }
    }

    private var updatesTab: some View {
        let info = store.updateInfo
        let statusColor: Color = {
            switch info?.status {
            case .updateRequired: return ChakaTheme.warning
            case .updateAvailable: return ChakaTheme.cobaltBright
            case .upToDate: return ChakaTheme.positive
            case .error: return ChakaTheme.danger
            default: return ChakaTheme.muted
            }
        }()
        let statusText: String = {
            switch info?.status {
            case .upToDate: return l10n.text(.upToDate)
            case .updateAvailable: return l10n.format(.updateAvailableBadge, info?.displayLatestVersion ?? "")
            case .updateRequired: return l10n.format(.updateRequiredBadge, (info?.displayMinVersion.isEmpty == false ? info?.displayMinVersion : info?.displayLatestVersion) ?? "")
            case .error: return info?.error ?? l10n.text(.checkFailed)
            default: return l10n.text(.updateNotConfigured)
            }
        }()

        return settingsCard(title: l10n.text(.softwareUpdate)) {
            keyValueRow(l10n.text(.appVersionLabel), "v\(store.appVersion)")
            Rectangle().fill(ChakaTheme.hairline).frame(height: 1)

            HStack {
                Text(statusText)
                    .font(ChakaFont.caption)
                    .foregroundStyle(statusColor)
                Spacer()
                Button { store.checkForUpdates(force: true) } label: {
                    if store.isCheckingUpdate {
                        ProgressView().scaleEffect(0.75).tint(ChakaTheme.cobaltBright)
                    } else {
                        Text(l10n.text(.checkForUpdates))
                            .font(ChakaFont.captionStrong)
                            .foregroundStyle(ChakaTheme.porcelain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surfaceHover))
                .disabled(store.isCheckingUpdate)
            }
            .padding(.vertical, 8)

            if store.hasUpdateAttention, info?.actionURL != nil {
                Button { store.openUpdatePage() } label: {
                    Text(l10n.text(.openUpdatePage))
                        .font(ChakaFont.bodyStrong)
                        .foregroundStyle(ChakaTheme.porcelain)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.cobalt))
                }
            }

            if let notes = info?.notesUrl, !notes.isEmpty {
                Button { IOSPlatform.openInSafari(notes) } label: {
                    Text(l10n.text(.releaseNotes))
                        .font(ChakaFont.captionStrong)
                        .foregroundStyle(ChakaTheme.cobaltBright)
                        .padding(.top, 6)
                }
            }

            if let err = store.updateError, !err.isEmpty {
                Text(err)
                    .font(ChakaFont.caption)
                    .foregroundStyle(ChakaTheme.danger)
                    .padding(.top, 4)
            }

            Rectangle().fill(ChakaTheme.hairline).frame(height: 1).padding(.vertical, 6)
            Toggle(isOn: Binding(
                get: { info?.autoCheck ?? true },
                set: { store.setAutoCheckUpdates($0) }
            )) {
                Text(l10n.text(.autoCheckUpdates))
                    .font(ChakaFont.body)
                    .foregroundStyle(ChakaTheme.porcelain)
            }
            .tint(ChakaTheme.cobalt)
        }
    }

    private var accountTab: some View {
        let account = store.state?.account
        let ver = store.versionInfo

        return VStack(spacing: 12) {
            if account?.bound != true {
                settingsCard(title: l10n.text(.account)) {
                    Text(l10n.text(.signedOutSettingsPrompt))
                        .font(ChakaFont.caption)
                        .foregroundStyle(ChakaTheme.muted)
                    Button { dismiss() } label: {
                        Text(l10n.text(.openSignIn))
                            .font(ChakaFont.bodyStrong)
                            .foregroundStyle(ChakaTheme.porcelain)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.cobalt))
                    }
                    .padding(.top, 8)
                }
            } else if let account {
                settingsCard(title: l10n.text(.account)) {
                    keyValueRow(l10n.text(.account), account.displayName)
                    if let host = account.serviceHost {
                        Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                        keyValueRow(l10n.text(.service), host)
                    }
                    if let secs = account.updateIntervalSecs, secs > 0 {
                        Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                        let label = secs >= 3600
                            ? l10n.format(.syncEveryHours, "\(secs / 3600)")
                            : l10n.format(.syncEveryMinutes, "\(max(1, secs / 60))")
                        keyValueRow(l10n.text(.autoSync), label)
                    }
                    Button { confirmSignOut = true } label: {
                        Text(l10n.text(.signOutEllipsis))
                            .font(ChakaFont.captionStrong)
                            .foregroundStyle(ChakaTheme.danger)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.canvas))
                            .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairlineStrong, lineWidth: 1))
                    }
                    .padding(.top, 8)
                }
            }

            settingsCard(title: l10n.text(.details)) {
                keyValueRow(l10n.text(.appVersionLabel), "v\(store.appVersion)")
                Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                keyValueRow(l10n.text(.core), ver?.coreVersion.isEmpty == false ? ver!.coreVersion : "-")
                Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                keyValueRow(l10n.text(.protocolLabel), ver?.protocolVersion.isEmpty == false ? ver!.protocolVersion : ProtocolV1.version)
                Rectangle().fill(ChakaTheme.hairline).frame(height: 1)
                keyValueRow(l10n.text(.mode), store.state?.tunnelMode.rawValue ?? TunnelMode.tun.rawValue)

                Button {
                    var lines = [
                        "Chaka iOS v\(store.appVersion)",
                        "Core: \(ver?.coreVersion ?? "")",
                        "Protocol: \(ver?.protocolVersion ?? ProtocolV1.version)",
                    ]
                    if let host = account?.serviceHost {
                        lines.append("Service: \(host)")
                    }
                    IOSPlatform.copyToClipboard(lines.joined(separator: "\n"))
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "doc.on.doc")
                        Text(l10n.text(.copyInfo))
                    }
                    .font(ChakaFont.captionStrong)
                    .foregroundStyle(ChakaTheme.cobaltBright)
                    .padding(.top, 8)
                }
            }
        }
    }

    private func settingsCard<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(ChakaFont.captionStrong)
                .foregroundStyle(ChakaTheme.faint)
                .padding(.bottom, 2)
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).fill(ChakaTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusCard).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
    }

    private func keyValueRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(ChakaFont.caption)
                .foregroundStyle(ChakaTheme.muted)
            Spacer()
            Text(value)
                .font(ChakaFont.bodyStrong.monospacedDigit())
                .foregroundStyle(ChakaTheme.porcelain)
                .lineLimit(1)
        }
        .padding(.vertical, 7)
    }

    private static func sampleHostMetrics() -> (footprintMB: Double, cpuSeconds: Double) {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let footprint = kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000
        return (footprint, cpu)
    }
}
