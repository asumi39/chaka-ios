import ChakaIOSKit
import Foundation
import NetworkExtension

enum BootstrapPhase: Equatable {
    case loading
    case failed(String)
    case ready
}

@MainActor
final class AppStore: ObservableObject {
    @Published var phase: BootstrapPhase = .loading
    @Published var state: StateSnapshot?
    @Published var versionInfo: VersionInfo?
    @Published var vpnStatus: NEVPNStatus = .invalid
    @Published var delays: [String: Int] = [:]
    @Published var isBootstrapping = false
    @Published var isBusy = false
    @Published var isTestingDelays = false
    @Published var isCheckingUpdate = false
    @Published var errorMessage: String?
    @Published var updateError: String?
    @Published var lastDiag: DiagResult?
    @Published var activeAnnouncement: AnnouncementInfo?
    @Published var selectedSettingsTab: SettingsTabID = .general
    @Published var language: AppLanguage
    @Published var connectOnDemand: Bool
    @Published var dismissedUpdateVersion: String?
    @Published var dismissedAnnouncements: Set<String>
    @Published var sessionDismissedAnnouncements: Set<String> = []

    let tunnelManager: TunnelManager
    let clientLogs = ClientLogBuffer()
    private let client: CoreClient
    private let prefs: IOSPreferences
    private var pollTask: Task<Void, Never>?
    private var connectWatchdogTask: Task<Void, Never>?
    private var wasConnecting = false
    private var wasConnected = false
    private var userRequestedDisconnect = false
    private var retryHandler: (() async -> Void)?
    private var isInitialized = false
    private var isSceneActive = true
    private var pushDecodeInFlight = false
    private var pendingPushJSON: String?

    init(
        tunnelManager: TunnelManager = TunnelManager(),
        prefs: IOSPreferences = .makeShared()
    ) {
        self.tunnelManager = tunnelManager
        self.client = CoreClient(transport: HybridIOSCoreTransport(tunnelManager: tunnelManager))
        self.prefs = prefs

        let hasAccount = TunnelIPC.hasPersistedAccount(in: tunnelManager.dataDirectory)
        self.language = prefs.language
        self.connectOnDemand = prefs.isConnectOnDemandEnabled(hasBoundAccount: hasAccount)
        self.dismissedUpdateVersion = prefs.dismissedUpdateVersion
        self.dismissedAnnouncements = prefs.dismissedAnnouncements

        tunnelManager.onStatusChange = { [weak self] status in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Deduplicate repeated identical status notifications so a
                // re-posted .connected never fires @Published redraws or
                // re-runs On-Demand/RPC handoffs in a feedback loop.
                guard status != self.vpnStatus else { return }
                self.vpnStatus = status
                self.clientLogs.append(level: "info", message: "VPN status -> \(status.rawValue)")
                switch status {
                case .connecting:
                    self.wasConnecting = true
                    self.userRequestedDisconnect = false
                    self.startConnectWatchdog()
                case .connected:
                    self.connectWatchdogTask?.cancel()
                    self.connectWatchdogTask = nil
                    self.wasConnecting = false
                    self.wasConnected = true
                    self.userRequestedDisconnect = false
                    self.errorMessage = nil
                    self.tunnelManager.clearStartupDiagnostics()
                    if self.connectOnDemand && self.isBound {
                        await self.tunnelManager.syncOnDemandPreference(enabled: true, hasBoundAccount: true)
                    }
                    await self.refreshStateFromCore()
                case .disconnected:
                    self.connectWatchdogTask?.cancel()
                    self.connectWatchdogTask = nil
                    let unexpectedDrop = (self.wasConnecting || self.wasConnected) && !self.userRequestedDisconnect
                    let wasMidSessionDrop = self.wasConnected && !self.userRequestedDisconnect
                    self.wasConnecting = false
                    self.wasConnected = false
                    self.userRequestedDisconnect = false
                    if unexpectedDrop {
                        if let diag = await self.tunnelManager.loadStartupDiagnostics(), !diag.isEmpty {
                            self.clientLogs.append(level: "error", message: "Unexpected disconnect: \(diag)")
                            self.errorMessage = diag
                            self.retryHandler = { [weak self] in self?.connectVPN() }
                            IOSPlatform.notificationHaptic(.error)
                            if wasMidSessionDrop {
                                await self.tunnelManager.syncOnDemandPreference(enabled: false, hasBoundAccount: self.isBound)
                            }
                        } else if wasMidSessionDrop {
                            // Mid-session silent disconnect (e.g. Jetsam kill): disarm On-Demand to prevent a background respawn loop.
                            self.clientLogs.append(level: "warn", message: "Mid-session silent disconnect; disarmed On-Demand")
                            await self.tunnelManager.syncOnDemandPreference(enabled: false, hasBoundAccount: self.isBound)
                        }
                    }
                    await self.refreshStateFromCore()
                default:
                    break
                }
            }
        }
        tunnelManager.onSnapshotPush = { [weak self] rawJSON in
            Task { @MainActor [weak self] in
                guard let self else { return }
                // Coalesce connect-time push bursts: one decode at a time,
                // only the latest payload matters.
                if self.pushDecodeInFlight {
                    self.pendingPushJSON = rawJSON
                    return
                }
                self.pushDecodeInFlight = true
                var next: String? = rawJSON
                while let json = next {
                    next = nil
                    if let snap = await self.client.decodeSnapshotOffMain(json) {
                        self.applySnapshotIfChanged(snap)
                    }
                    next = self.pendingPushJSON
                    self.pendingPushJSON = nil
                }
                self.pushDecodeInFlight = false
            }
        }
    }

    var locale: ResolvedLocale { language.resolve() }
    var l10n: L10n { L10n(locale: locale) }
    var isBound: Bool { state?.account.bound == true }
    var isConnected: Bool { state?.connected == true || vpnStatus == .connected }
    var isConnecting: Bool { vpnStatus == .connecting || vpnStatus == .reasserting }
    var trayState: TrayState {
        if isConnected {
            return state?.activeTailnetId?.isEmpty == false ? .proxyTailnet : .proxy
        }
        return .off
    }
    var appVersion: String {
        if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String, !v.isEmpty {
            return v
        }
        return "0.2.0"
    }
    var updateInfo: UpdateInfo? { state?.update }
    var hasUpdateAttention: Bool {
        guard let status = updateInfo?.status else { return false }
        return status == .updateAvailable || status == .updateRequired
    }
    var hasPendingTailnetAuth: Bool {
        state?.tailnets.contains { $0.status == "starting" || $0.status == "needs_auth" } == true
    }
    var visibleError: String? {
        if let errorMessage, !errorMessage.isEmpty { return errorMessage }
        if let last = state?.lastError, !last.isEmpty { return last }
        return nil
    }
    var canRetryError: Bool { retryHandler != nil }

    var visibleUpdateBanner: UpdateInfo? {
        guard let info = state?.update else { return nil }
        if info.status == .updateRequired { return info }
        if info.status == .updateAvailable {
            return info.latestVersion == dismissedUpdateVersion ? nil : info
        }
        return nil
    }

    var pendingAnnouncement: AnnouncementInfo? {
        guard let ann = state?.announcement,
              ann.validURL != nil,
              !ann.isExpired(),
              !sessionDismissedAnnouncements.contains(ann.id) else {
            return nil
        }
        if ann.once && dismissedAnnouncements.contains(ann.id) {
            return nil
        }
        return ann
    }

    var activeLineDelay: Int? {
        guard let item = state?.selectedNodeItem else { return nil }
        let d = delays[item.name] ?? item.delayMs ?? 0
        return d == 0 ? nil : d
    }

    func start(force: Bool = false) {
        if !force && isInitialized && phase == .ready && state != nil {
            return
        }
        guard !isBootstrapping else { return }
        isBootstrapping = true
        errorMessage = nil
        if state == nil { phase = .loading }

        Task {
            do {
                _ = await tunnelManager.loadManager()
                vpnStatus = tunnelManager.currentStatus
                // Cold start: render the cached snapshot immediately instead
                // of holding the bootstrap screen while the offline Go core
                // initializes and parses config. Fresh state replaces it below.
                if state == nil, let cached = tunnelManager.cachedSnapshot() {
                    state = cached
                    phase = .ready
                }
                let ver = try await client.getVersion()
                let snap = try await client.fetchState()
                if snap.account.bound {
                    prefs.enablePostSignInDefaultsIfUnset()
                }
                versionInfo = ver
                state = snap
                connectOnDemand = prefs.isConnectOnDemandEnabled(hasBoundAccount: snap.account.bound)
                isInitialized = true
                phase = .ready
                isBootstrapping = false
                clientLogs.append(level: "info", message: "Ready (core \(ver.coreVersion), mode \(ver.kernelMode))")
                startPolling()
                maybeClaimAnnouncement()
                if snap.update?.autoCheck != false {
                    // Defer the update check so its network + redraw does not
                    // compete with first-frame rendering on cold start.
                    Task { [weak self] in
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        guard let self,
                              self.isSceneActive,
                              self.vpnStatus != .connecting,
                              self.vpnStatus != .disconnecting,
                              !self.tunnelManager.isStartingTunnel else {
                            return
                        }
                        self.checkForUpdates(force: false)
                    }
                }
            } catch {
                clientLogs.append(level: "error", message: "Bootstrap failed: \(error.localizedDescription)")
                isBootstrapping = false
                errorMessage = error.localizedDescription
                if state == nil {
                    phase = .failed(error.localizedDescription)
                }
            }
        }
    }

    func refreshStateFromCore() async {
        guard isInitialized, vpnStatus != .connecting, vpnStatus != .disconnecting else { return }
        if let snap = try? await client.fetchState() {
            applySnapshotIfChanged(snap)
        }
    }

    func setLanguage(_ next: AppLanguage) {
        language = next
        prefs.language = next
    }

    func setConnectOnDemand(_ enabled: Bool) {
        connectOnDemand = enabled
        prefs.connectOnDemand = enabled
        Task {
            await tunnelManager.syncOnDemandPreference(enabled: enabled, hasBoundAccount: isBound)
        }
    }

    func dismissError() {
        retryHandler = nil
        errorMessage = nil
    }

    func retryLastAction() {
        guard let action = retryHandler else { return }
        Task { await action() }
    }

    func dismissOptionalUpdate() {
        guard let info = state?.update,
              info.status == .updateAvailable,
              let ver = info.latestVersion, !ver.isEmpty else {
            return
        }
        dismissedUpdateVersion = ver
        prefs.dismissedUpdateVersion = ver
    }

    func maybeClaimAnnouncement() {
        guard let pending = pendingAnnouncement else { return }
        if activeAnnouncement?.id == pending.id { return }
        activeAnnouncement = pending
    }

    func dismissAnnouncement(_ ann: AnnouncementInfo) {
        sessionDismissedAnnouncements.insert(ann.id)
        if ann.once {
            dismissedAnnouncements.insert(ann.id)
            prefs.markAnnouncementDismissed(ann.id)
        }
        if activeAnnouncement?.id == ann.id {
            activeAnnouncement = nil
        }
    }

    func handleOpenURL(_ url: URL) {
        let raw = url.absoluteString.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = raw.lowercased()
        if lower.hasPrefix("chaka://auth") || lower.hasPrefix("asumi://bind") {
            bindAccount(raw)
        }
    }

    func bindAccount(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        runAction(retry: { [weak self] in self?.bindAccount(trimmed) }) {
            let snap = try await self.client.bindAccount(input: trimmed)
            if snap.account.bound {
                self.prefs.enablePostSignInDefaultsIfUnset()
            }
            self.state = snap
            self.connectOnDemand = self.prefs.isConnectOnDemandEnabled(hasBoundAccount: snap.account.bound)
            await self.tunnelManager.syncOnDemandPreference(enabled: self.connectOnDemand, hasBoundAccount: snap.account.bound)
            IOSPlatform.notificationHaptic(.success)
            self.maybeClaimAnnouncement()
            if snap.account.bound {
                Task { [weak self] in
                    await self?.tunnelManager.prefetchAssetsIfNeeded()
                }
            }
        }
    }

    func refreshAccount() {
        runAction(retry: { [weak self] in self?.refreshAccount() }) {
            let snap = try await self.client.refreshAccount()
            self.applySnapshotIfChanged(snap)
            self.maybeClaimAnnouncement()
        }
    }

    func signOut() {
        runAction {
            if self.isConnected || self.isConnecting {
                self.userRequestedDisconnect = true
                self.connectWatchdogTask?.cancel()
                self.connectWatchdogTask = nil
                await self.tunnelManager.stopTunnel()
            }
            let snap = try await self.client.unbindAccount()
            self.state = snap
            self.delays = [:]
            self.lastDiag = nil
            self.connectOnDemand = self.prefs.isConnectOnDemandEnabled(hasBoundAccount: false)
            await self.tunnelManager.syncOnDemandPreference(enabled: false, hasBoundAccount: false)
        }
    }

    func toggleConnect() {
        if isConnected || isConnecting {
            disconnectVPN()
        } else {
            connectVPN()
        }
    }

    func connectVPN() {
        errorMessage = nil
        #if targetEnvironment(simulator)
        errorMessage = l10n.text(.simulatorVpnUnsupported)
        IOSPlatform.notificationHaptic(.warning)
        return
        #else
        userRequestedDisconnect = false
        wasConnecting = true
        runAction(retry: { [weak self] in self?.connectVPN() }) {
            do {
                try await self.tunnelManager.startTunnel(hasBoundAccount: self.isBound)
                IOSPlatform.notificationHaptic(.success)
            } catch {
                self.wasConnecting = false
                throw error
            }
        }
        #endif
    }

    func disconnectVPN() {
        errorMessage = nil
        userRequestedDisconnect = true
        connectWatchdogTask?.cancel()
        connectWatchdogTask = nil
        Task {
            await tunnelManager.stopTunnel()
            IOSPlatform.selectionHaptic()
        }
    }

    func setMode(_ mode: ProxyMode) {
        runAction(retry: { [weak self] in self?.setMode(mode) }) {
            let snap = try await self.client.setMode(mode: mode)
            self.applySnapshotIfChanged(snap)
            IOSPlatform.selectionHaptic()
        }
    }

    func selectNode(_ nodeName: String) {
        runAction(retry: { [weak self] in self?.selectNode(nodeName) }) {
            let snap = try await self.client.selectNode(node: nodeName)
            self.applySnapshotIfChanged(snap)
            IOSPlatform.selectionHaptic()
        }
    }

    func testDelays() {
        guard !isTestingDelays, isConnected else { return }
        isTestingDelays = true
        Task {
            defer { isTestingDelays = false }
            do {
                let report = try await client.testDelays()
                delays = report.delays
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func addEmbeddedTailnet(_ params: AddEmbeddedTailnetParams, completion: @escaping (Bool) -> Void) {
        guard !isBusy else {
            completion(false)
            return
        }
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                _ = try await client.addEmbeddedTailnet(params)
                let snap = try await client.fetchState()
                applySnapshotIfChanged(snap)
                completion(true)
            } catch {
                errorMessage = error.localizedDescription
                completion(false)
            }
        }
    }

    func startTailnetLogin(_ params: StartTailnetLoginParams, completion: @escaping (TailnetProfile?) -> Void) {
        guard !isBusy else {
            completion(nil)
            return
        }
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                let prof = try await client.startTailnetLogin(params)
                if let snap = try? await client.fetchState() {
                    applySnapshotIfChanged(snap)
                }
                if let authURL = prof.authUrl, !authURL.isEmpty {
                    IOSPlatform.openInSafari(authURL)
                }
                completion(prof)
            } catch {
                errorMessage = error.localizedDescription
                completion(nil)
            }
        }
    }

    func cancelTailnetLogin(id: String) {
        Task {
            do {
                let snap = try await client.cancelTailnetLogin(id: id)
                applySnapshotIfChanged(snap)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func switchTailnet(id: String?) {
        runAction(retry: { [weak self] in self?.switchTailnet(id: id) }) {
            let snap: StateSnapshot
            if let id {
                snap = try await self.client.switchTailnet(id: id)
            } else {
                snap = try await self.client.disconnectTailnet()
            }
            self.applySnapshotIfChanged(snap)
            IOSPlatform.selectionHaptic()
        }
    }

    func removeTailnet(id: String) {
        runAction {
            _ = try await self.client.removeTailnet(id: id)
            let snap = try await self.client.fetchState()
            self.applySnapshotIfChanged(snap)
        }
    }

    func runDiag() {
        runAction(retry: { [weak self] in self?.runDiag() }) {
            let result = try await self.client.runDiag()
            self.lastDiag = result
        }
    }

    func setAutoCheckUpdates(_ enabled: Bool) {
        updateError = nil
        Task {
            do {
                _ = try await client.setUpdateConfig(SetUpdateConfigParams(autoCheck: enabled))
                let snap = try await client.fetchState()
                applySnapshotIfChanged(snap)
            } catch {
                updateError = error.localizedDescription
            }
        }
    }

    func checkForUpdates(force: Bool = true) {
        guard !isCheckingUpdate else { return }
        isCheckingUpdate = true
        updateError = nil
        Task {
            defer { isCheckingUpdate = false }
            do {
                _ = try await client.checkUpdate(
                    CheckUpdateParams(
                        currentVersion: appVersion,
                        platform: "ios-arm64",
                        force: force
                    )
                )
                let snap = try await client.fetchState()
                applySnapshotIfChanged(snap)
            } catch {
                if force {
                    updateError = error.localizedDescription
                }
            }
        }
    }

    func openUpdatePage() {
        guard let url = updateInfo?.actionURL else { return }
        IOSPlatform.openInSafari(url)
    }

    private func applySnapshotIfChanged(_ next: StateSnapshot) {
        let prevBound = isBound
        if let current = state, current.isSemanticallyEqual(to: next) {
            return
        }
        if !prevBound && next.account.bound {
            prefs.enablePostSignInDefaultsIfUnset()
        }
        state = next
        connectOnDemand = prefs.isConnectOnDemandEnabled(hasBoundAccount: next.account.bound)
        maybeClaimAnnouncement()
    }

    func setSceneActive(_ active: Bool) {
        isSceneActive = active
        if active && isInitialized {
            startPolling()
        } else if !active {
            pollTask?.cancel()
            pollTask = nil
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        guard isSceneActive else { return }
        pollTask = Task {
            while !Task.isCancelled {
                // Push notifications cover real mutations; polling is only a
                // fallback, so 10s is plenty outside tailnet-auth waiting.
                let ns: UInt64 = hasPendingTailnetAuth ? 1_500_000_000 : 10_000_000_000
                try? await Task.sleep(nanoseconds: ns)
                guard !Task.isCancelled, isSceneActive else { break }
                if vpnStatus == .connecting || vpnStatus == .disconnecting {
                    continue
                }
                if let snap = try? await client.fetchState() {
                    applySnapshotIfChanged(snap)
                }
            }
        }
    }

    private func startConnectWatchdog() {
        connectWatchdogTask?.cancel()
        connectWatchdogTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard !Task.isCancelled, let self, self.vpnStatus == .connecting else { return }
            let diag = await self.tunnelManager.loadStartupDiagnostics()
            self.userRequestedDisconnect = true
            await self.tunnelManager.stopTunnel()
            if let diag, !diag.isEmpty {
                self.errorMessage = diag
            } else {
                self.errorMessage = "VPN connection timed out."
            }
            self.retryHandler = { [weak self] in self?.connectVPN() }
            IOSPlatform.notificationHaptic(.error)
        }
    }

    private func runAction(retry: (() -> Void)? = nil, _ operation: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        retryHandler = nil
        isBusy = true
        errorMessage = nil
        Task {
            defer { isBusy = false }
            do {
                try await operation()
            } catch {
                self.clientLogs.append(level: "error", message: error.localizedDescription)
                if let retry {
                    self.retryHandler = { retry() }
                }
                self.errorMessage = error.localizedDescription
                IOSPlatform.notificationHaptic(.error)
            }
        }
    }

    func tailLogs(afterSeq: UInt64, limit: Int = 200) async -> LogsResult? {
        try? await client.tailLogs(afterSeq: afterSeq, limit: limit)
    }

    func clearAllLogs() async {
        clientLogs.clear()
        do {
            _ = try await client.clearLogs()
        } catch {
            clientLogs.append(level: "warn", message: "Clear core logs failed: \(error.localizedDescription)")
        }
    }

    func setCoreLogLevel(_ level: String) async -> String? {
        do {
            let res = try await client.setLogLevel(level)
            clientLogs.append(level: "info", message: "Core log level set to \(res.logLevel)")
            return res.logLevel
        } catch {
            clientLogs.append(level: "error", message: "Set core log level failed: \(error.localizedDescription)")
            return nil
        }
    }

    func resetCoreLogLevelInBackground(level: String = "warn") {
        Task {
            _ = try? await client.setLogLevel(level)
        }
    }
}
