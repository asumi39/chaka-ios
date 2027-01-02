import ChakaIOSKit
import Darwin
import Foundation
import SwiftUI

struct DebugConsoleSheetView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private static let maxDisplayEntries = 1500
    private static let levelFilters = ["all", "debug", "info", "warn", "error"]
    private static let sourceFilters = ["all", "core", "mihomo", "helper", "sub", "tailscale", "sysproxy", "updater", "ipc", "client"]
    private static let coreLevels = ["warn", "info", "debug", "error"]

    @State private var coreEntries: [LogEntry] = []
    @State private var seenKeys: Set<String> = []
    @State private var mergedEntries: [LogEntry] = []
    @State private var lastCoreSeq: UInt64 = 0
    @State private var stats: RuntimeStats?
    @State private var coreOffline = false

    @State private var isLive = true
    @State private var selectedLevel = "all"
    @State private var selectedSource = "all"
    @State private var searchQuery = ""
    @State private var coreLevel = "warn"
    @State private var didElevateCoreLevel = false
    @State private var copiedFlash = false

    // Consolidated extension + host diagnostics moved out of main SettingsView.
    @State private var tunnelMetrics: TunnelMetrics?
    @State private var hostMetrics: (footprintMB: Double, cpuSeconds: Double, cpuPercent: Double?)?
    @State private var prevHostSample: (uptime: TimeInterval, cpuSeconds: Double)?
    @State private var hostDiag: HostTunnelDiagnostics?

    private var l10n: L10n { store.l10n }

    private var filteredEntries: [LogEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return mergedEntries.filter { entry in
            if selectedLevel != "all", entry.level.lowercased() != selectedLevel { return false }
            if selectedSource != "all", entry.source.lowercased() != selectedSource { return false }
            if !q.isEmpty {
                let hay = "\(entry.source) \(entry.level) \(entry.message)".lowercased()
                if !hay.contains(q) { return false }
            }
            return true
        }
    }

    var body: some View {
        ZStack {
            ChakaTheme.canvas.ignoresSafeArea()

            VStack(spacing: 8) {
                headerBar
                metricsCard
                levelFilterRow
                sourceFilterRow
                searchAndCoreLevelBar
                logViewport
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)
        }
        .task(id: isLive) {
            guard isLive else { return }
            while !Task.isCancelled && isLive {
                await pollOnce()
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            }
        }
        .onDisappear {
            if didElevateCoreLevel {
                store.resetCoreLogLevelInBackground()
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            Text(l10n.text(.debugConsoleTitle))
                .font(ChakaFont.headline)
                .foregroundStyle(ChakaTheme.porcelain)

            Text(l10n.text(isLive ? .debugLive : .debugPaused))
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(isLive ? ChakaTheme.positive : ChakaTheme.warning)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(
                    Capsule().fill(isLive ? ChakaTheme.positive.opacity(0.16) : ChakaTheme.warningSoft)
                )

            Spacer()

            Button {
                isLive.toggle()
            } label: {
                Image(systemName: isLive ? "pause.fill" : "play.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(ChakaTheme.porcelain)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(l10n.text(isLive ? .debugPause : .debugResume))

            Button {
                copyLogs()
            } label: {
                Image(systemName: copiedFlash ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 13))
                    .foregroundStyle(copiedFlash ? ChakaTheme.positive : ChakaTheme.muted)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(l10n.text(.debugCopyLogs))

            Button {
                coreEntries.removeAll()
                seenKeys.removeAll()
                mergedEntries.removeAll()
                Task { await store.clearAllLogs() }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 13))
                    .foregroundStyle(ChakaTheme.danger)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(l10n.text(.debugClear))

            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(ChakaTheme.muted)
                    .frame(width: 30, height: 30)
            }
            .accessibilityLabel(l10n.text(.done))
        }
    }

    private var metricsCard: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let s = stats {
                Text("core v\(s.coreVersion) · up \(Self.formatUptime(s.uptimeSeconds)) · heap \(ByteFormat.human(s.heapAllocBytes))/\(ByteFormat.human(s.heapSysBytes)) · GC \(s.numGC) · GR \(s.goroutines) · conn \(s.connections)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.porcelain)
                Text("proxy ↑\(ByteFormat.human(s.uploadBytes)) ↓\(ByteFormat.human(s.downloadBytes))\(s.mobileMode ? " · mobile" : "")")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.muted)
            } else {
                Text(coreOffline ? l10n.text(.offline) : "—")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.faint)
            }

            if let m = tunnelMetrics {
                let mb = { (b: Int64) in String(format: "%.1f MB", Double(b) / 1_048_576) }
                let cpuRate = m.cpuPercent.map { String(format: " (%.0f%%)", $0) } ?? ""
                let gcRate = m.gcPerMin.map { String(format: " (%.0f/m)", $0) } ?? ""
                Text("ext \(mb(m.physFootprintBytes)) · peak \(mb(m.peakPhysFootprintBytes))/50 MB · cpu \(String(format: "%.1f", m.cpuSeconds))s\(cpuRate) · GC \(m.goNumGC)\(gcRate)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.muted)
                if let ip = m.tunInPackets, let op = m.tunOutPackets {
                    let ifaceLabel = m.utunName.map { "tun(\($0))" } ?? "tun"
                    let inRate = m.tunInPktsPerSec.map { String(format: " (%.1f/s)", $0) } ?? ""
                    let outRate = m.tunOutPktsPerSec.map { String(format: " (%.1f/s)", $0) } ?? ""
                    Text("\(ifaceLabel) in \(ip)\(inRate) · out \(op)\(outRate) · conns \(m.connections ?? 0)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(ChakaTheme.faint)
                }
            }
            if let h = hostMetrics {
                let hRate = h.cpuPercent.map { String(format: " (%.0f%%)", $0) } ?? ""
                Text("host \(String(format: "%.1f", h.footprintMB)) MB · cpu \(String(format: "%.1f", h.cpuSeconds))s\(hRate)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.faint)
            }
            if let d = hostDiag {
                Text("vpnEv \(d.statusDelivered) (dup \(d.statusDuplicates)/ign \(d.statusIgnored)) · prefs \(d.loadPrefsCalls)/\(d.savePrefsCalls) · rpc \(d.providerRPCCalls)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(ChakaTheme.faint)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).fill(ChakaTheme.surface))
        .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusControl).strokeBorder(ChakaTheme.hairline, lineWidth: 1))
    }

    private var levelFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Self.levelFilters, id: \.self) { lvl in
                    pillButton(
                        label: lvl == "all" ? l10n.text(.debugAllLevels) : lvl.uppercased(),
                        active: selectedLevel == lvl,
                        accent: ChakaTheme.cobaltBright
                    ) {
                        selectedLevel = lvl
                    }
                }
            }
        }
    }

    private var sourceFilterRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Self.sourceFilters, id: \.self) { src in
                    pillButton(
                        label: src == "all" ? l10n.text(.debugAllSources) : src,
                        active: selectedSource == src,
                        accent: ChakaTheme.cobaltBright
                    ) {
                        selectedSource = src
                    }
                }
            }
        }
    }

    private var searchAndCoreLevelBar: some View {
        VStack(spacing: 6) {
            TextField(l10n.text(.debugSearchPlaceholder), text: $searchQuery)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(ChakaTheme.porcelain)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).fill(ChakaTheme.surface))
                .overlay(RoundedRectangle(cornerRadius: ChakaTheme.radiusInner).strokeBorder(ChakaTheme.hairline, lineWidth: 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    Text(l10n.text(.debugLogLevel))
                        .font(.system(size: 11))
                        .foregroundStyle(ChakaTheme.faint)
                    ForEach(Self.coreLevels, id: \.self) { lvl in
                        pillButton(
                            label: lvl.uppercased(),
                            active: coreLevel == lvl,
                            accent: ChakaTheme.glacier
                        ) {
                            if lvl != "warn" {
                                didElevateCoreLevel = true
                            }
                            Task {
                                if let applied = await store.setCoreLogLevel(lvl) {
                                    coreLevel = applied.lowercased()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var logViewport: some View {
        let items = filteredEntries
        return ZStack {
            RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                .fill(Color(red: 0.039, green: 0.059, blue: 0.102))
            RoundedRectangle(cornerRadius: ChakaTheme.radiusControl)
                .strokeBorder(ChakaTheme.hairline, lineWidth: 1)

            if items.isEmpty {
                Text(l10n.text(.debugNoLogs))
                    .font(ChakaFont.caption)
                    .foregroundStyle(ChakaTheme.faint)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 3) {
                            ForEach(items) { entry in
                                HStack(alignment: .top, spacing: 4) {
                                    Text(Self.shortTime(entry.time))
                                        .foregroundStyle(ChakaTheme.faint)
                                    Text("[\(entry.level.uppercased())]")
                                        .foregroundStyle(Self.levelColor(entry.level))
                                        .fontWeight(.semibold)
                                    Text("[\(entry.source)]")
                                        .foregroundStyle(ChakaTheme.glacier)
                                    Text(entry.message)
                                        .foregroundStyle(ChakaTheme.porcelain)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .font(.system(size: 10, design: .monospaced))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 1)
                                .id(entry.id)
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .onChange(of: items.count) { _ in
                        if isLive, let last = items.last {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func pillButton(label: String, active: Bool, accent: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .foregroundStyle(active ? ChakaTheme.porcelain : ChakaTheme.muted)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 10)
                        .fill(active ? accent.opacity(0.18) : ChakaTheme.surface)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(active ? accent.opacity(0.55) : ChakaTheme.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func pollOnce() async {
        // Sample extension + host metrics alongside live logs.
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

        let localSnap = store.clientLogs.snapshot()
        if let res = await store.tailLogs(afterSeq: lastCoreSeq, limit: 200) {
            coreOffline = false
            stats = res.stats
            if !res.logLevel.isEmpty {
                coreLevel = res.logLevel.lowercased()
            }
            if res.nextSeq > lastCoreSeq {
                lastCoreSeq = res.nextSeq
            }
            for entry in res.entries ?? [] {
                let key = entry.id
                if seenKeys.insert(key).inserted {
                    coreEntries.append(entry)
                }
            }
            if coreEntries.count > Self.maxDisplayEntries {
                let drop = coreEntries.count - Self.maxDisplayEntries
                for old in coreEntries.prefix(drop) {
                    seenKeys.remove(old.id)
                }
                coreEntries.removeFirst(drop)
            }
        } else {
            coreOffline = true
        }

        var combined = coreEntries + localSnap
        combined.sort { a, b in
            if a.time != b.time { return a.time < b.time }
            return a.seq < b.seq
        }
        if combined.count > Self.maxDisplayEntries {
            combined.removeFirst(combined.count - Self.maxDisplayEntries)
        }
        mergedEntries = combined
    }

    private func copyLogs() {
        var lines: [String] = ["Chaka iOS v\(store.appVersion) Debug Log"]
        if let s = stats {
            lines.append("core=v\(s.coreVersion) os=\(s.goos)/\(s.goarch) up=\(s.uptimeSeconds)s heap=\(ByteFormat.human(s.heapAllocBytes))/\(ByteFormat.human(s.heapSysBytes)) gc=\(s.numGC) gr=\(s.goroutines) conn=\(s.connections) upBytes=\(s.uploadBytes) downBytes=\(s.downloadBytes)")
        }
        if let m = tunnelMetrics {
            lines.append("ext_footprint=\(m.physFootprintBytes) ext_peak=\(m.peakPhysFootprintBytes) ext_cpu=\(m.cpuSeconds)")
        }
        if let h = hostMetrics {
            lines.append(String(format: "host_mb=%.1f host_cpu=%.1f", h.footprintMB, h.cpuSeconds))
        }
        for e in filteredEntries {
            lines.append("\(e.time) [\(e.level.uppercased())] [\(e.source)] \(e.message)")
        }
        IOSPlatform.copyToClipboard(lines.joined(separator: "\n"))
        copiedFlash = true
        Task {
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            copiedFlash = false
        }
    }

    private static func levelColor(_ level: String) -> Color {
        switch level.lowercased() {
        case "error": return ChakaTheme.danger
        case "warn": return ChakaTheme.warning
        case "debug": return ChakaTheme.faint
        default: return ChakaTheme.positive
        }
    }

    private static func shortTime(_ iso: String) -> String {
        guard let tIdx = iso.firstIndex(of: "T") else {
            return String(iso.prefix(12))
        }
        let after = iso[iso.index(after: tIdx)...].replacingOccurrences(of: "Z", with: "")
        return String(after.prefix(12))
    }

    private static func formatUptime(_ secs: Int64) -> String {
        let s = max(0, secs)
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m\(s % 60)s" }
        return "\(s / 3600)h\((s % 3600) / 60)m"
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
