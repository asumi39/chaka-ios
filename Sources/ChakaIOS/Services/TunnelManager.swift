import ChakaCoreRuntime
import ChakaIOSKit
import Foundation
import NetworkExtension

enum TunnelManagerError: LocalizedError {
    case simulatorUnsupported
    case managerUnavailable
    case tunnelNotConnected
    case tunnelTransitioning
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .simulatorUnsupported:
            return "Packet Tunnel VPN requires a signed physical iOS device."
        case .managerUnavailable:
            return "VPN configuration is unavailable."
        case .tunnelNotConnected:
            return "VPN tunnel is not connected."
        case .tunnelTransitioning:
            return "VPN tunnel is changing state."
        case .emptyResponse:
            return "VPN extension returned an empty response."
        }
    }
}

/// Manages `NETunnelProviderManager` lifecycle and enforces exclusive ownership of
/// App Group storage between the Host App (offline mode) and `ChakaTunnel.appex` (connected mode).
final class TunnelManager: @unchecked Sendable {
    let appGroupID: String
    let dataDirectory: URL

    var onStatusChange: (@Sendable (NEVPNStatus) -> Void)?
    var onSnapshotPush: (@Sendable (String) -> Void)?

    private let stateQueue = DispatchQueue(label: "\(Bundle.main.bundleIdentifier ?? "xyz.asumi.chaka").ios.tunnelmgr")
    private var manager: NETunnelProviderManager?
    private var statusObserver: NSObjectProtocol?
    private var darwinObserverRegistered = false
    private var offlineCoreActive = false

    private var tunnelBundleIdentifier: String {
        let hostID = Bundle.main.bundleIdentifier ?? "xyz.asumi.chaka"
        return "\(hostID).tunnel"
    }

    init(appGroupID: String = TunnelIPC.resolveAppGroupID()) {
        self.appGroupID = appGroupID
        self.dataDirectory = TunnelIPC.resolveDataDirectory(appGroupID: appGroupID)
        registerObservers()
    }

    deinit {
        if let statusObserver {
            NotificationCenter.default.removeObserver(statusObserver)
        }
        if darwinObserverRegistered {
            CFNotificationCenterRemoveEveryObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                Unmanaged.passUnretained(self).toOpaque()
            )
        }
    }

    var currentStatus: NEVPNStatus {
        manager?.connection.status ?? .invalid
    }

    var isTunnelActive: Bool {
        let status = currentStatus
        return status == .connected || status == .connecting || status == .reasserting
    }

    func loadManager() async -> NETunnelProviderManager? {
        #if targetEnvironment(simulator)
        return nil
        #else
        return await withCheckedContinuation { continuation in
            NETunnelProviderManager.loadAllFromPreferences { [weak self] managers, _ in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                let matched = managers?.first { mgr in
                    (mgr.protocolConfiguration as? NETunnelProviderProtocol)?.providerBundleIdentifier == self.tunnelBundleIdentifier
                }
                self.stateQueue.sync {
                    self.manager = matched
                }
                continuation.resume(returning: matched)
            }
        }
        #endif
    }

    func ensureManager(enableOnDemand: Bool) async throws -> NETunnelProviderManager {
        #if targetEnvironment(simulator)
        throw TunnelManagerError.simulatorUnsupported
        #else
        let target: NETunnelProviderManager
        if let existing = await loadManager() {
            target = existing
        } else {
            target = NETunnelProviderManager()
        }

        let proto = (target.protocolConfiguration as? NETunnelProviderProtocol) ?? NETunnelProviderProtocol()
        proto.providerBundleIdentifier = tunnelBundleIdentifier
        proto.serverAddress = "Chaka"
        proto.disconnectOnSleep = false
        proto.includeAllNetworks = false
        proto.excludeLocalNetworks = true
        target.protocolConfiguration = proto
        target.localizedDescription = "Chaka"
        target.isEnabled = true

        target.isOnDemandEnabled = enableOnDemand
        if enableOnDemand {
            let rule = NEOnDemandRuleConnect()
            rule.interfaceTypeMatch = .any
            target.onDemandRules = [rule]
        } else {
            target.onDemandRules = nil
        }

        try await savePreferences(target)
        try await reloadPreferences(target)
        stateQueue.sync {
            self.manager = target
        }
        return target
        #endif
    }

    func syncOnDemandPreference(enabled: Bool, hasBoundAccount: Bool) async {
        #if !targetEnvironment(simulator)
        guard let existing = await loadManager() else { return }
        // Only arm On-Demand after the tunnel is actually connected so failed startups
        // or signed-out states cannot spin in an infinite iOS reconnect loop.
        let shouldDemand = enabled && hasBoundAccount && existing.connection.status == .connected
        if existing.isOnDemandEnabled == shouldDemand { return }
        existing.isOnDemandEnabled = shouldDemand
        if shouldDemand {
            let rule = NEOnDemandRuleConnect()
            rule.interfaceTypeMatch = .any
            existing.onDemandRules = [rule]
        } else {
            existing.onDemandRules = nil
        }
        try? await savePreferences(existing)
        #endif
    }

    func startTunnel(hasBoundAccount: Bool) async throws {
        #if targetEnvironment(simulator)
        throw TunnelManagerError.simulatorUnsupported
        #else
        // Warm referenced rule-provider assets while the Host App still has direct network and RAM.
        await prefetchAssetsIfNeeded()

        // Release offline host-app core ownership before launching the isolated extension.
        await shutdownOfflineCoreAsync()

        let mgr = try await ensureManager(enableOnDemand: false)
        TunnelIPC.resetCrashLoopGuard(in: dataDirectory)
        TunnelIPC.saveTunnelError(nil, in: dataDirectory)
        TunnelIPC.saveStartupStage("launching_extension", in: dataDirectory)
        try mgr.connection.startVPNTunnel()
        #endif
    }

    func stopTunnel() async {
        #if !targetEnvironment(simulator)
        guard let mgr = await loadManager() else { return }
        // Disable On-Demand before stopping, otherwise iOS immediately reconnects.
        if mgr.isOnDemandEnabled || mgr.onDemandRules?.isEmpty == false {
            mgr.isOnDemandEnabled = false
            mgr.onDemandRules = nil
            try? await savePreferences(mgr)
        }
        mgr.connection.stopVPNTunnel()
        #endif
    }

    func prefetchAssetsIfNeeded() async {
        let shouldPrefetch = stateQueue.sync { offlineCoreActive }
        guard shouldPrefetch else { return }
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                ChakaCoreRuntime.prefetchAssets(timeoutSeconds: 8)
                continuation.resume()
            }
        }
    }

    func loadStartupDiagnostics() async -> String? {
        if let fileErr = TunnelIPC.loadTunnelError(in: dataDirectory), !fileErr.isEmpty {
            return fileErr
        }
        if let conn = stateQueue.sync(execute: { manager?.connection }) {
            let lastDisconnect: Error? = await withCheckedContinuation { continuation in
                conn.fetchLastDisconnectError { error in
                    continuation.resume(returning: error)
                }
            }
            if let nsErr = lastDisconnect as NSError? {
                let isBenignDisconnect = nsErr.domain == NEVPNConnectionErrorDomain && nsErr.code == 1
                let desc = nsErr.localizedDescription.trimmingCharacters(in: .whitespacesAndNewlines)
                if !isBenignDisconnect && !desc.isEmpty {
                    return desc
                }
            }
        }
        if let stage = TunnelIPC.loadStartupStage(in: dataDirectory), !stage.isEmpty, stage != "connected" {
            return "VPN extension stopped during \(stage) (possible memory or permission limit)."
        }
        return nil
    }

    func clearStartupDiagnostics() {
        TunnelIPC.saveTunnelError(nil, in: dataDirectory)
        TunnelIPC.saveStartupStage("connected", in: dataDirectory)
    }

    func sendProviderRPC(_ requestJSON: String) async throws -> String {
        guard let mgr = await loadManager(),
              let session = mgr.connection as? NETunnelProviderSession,
              session.status == .connected || session.status == .reasserting else {
            throw TunnelManagerError.tunnelNotConnected
        }
        guard let data = requestJSON.data(using: .utf8) else {
            throw RPCError(code: "encode_error", message: "Invalid UTF-8 RPC payload")
        }
        return try await withCheckedThrowingContinuation { continuation in
            do {
                try session.sendProviderMessage(data) { responseData in
                    guard let responseData,
                          let text = String(data: responseData, encoding: .utf8),
                          !text.isEmpty else {
                        continuation.resume(throwing: TunnelManagerError.emptyResponse)
                        return
                    }
                    continuation.resume(returning: text)
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    func ensureOfflineCoreInitialized() throws {
        try stateQueue.sync {
            if offlineCoreActive { return }
            try ChakaCoreRuntime.initialize(
                dataDir: dataDirectory.path,
                // 128 MiB soft cap: 0 meant ConfigureMobileMemory was skipped
                // entirely in the host (unbounded Go heap + all-core GOMAXPROCS),
                // which left host footprint at ~560 MB after handoff.
                memoryLimitMB: 128
            )
            ChakaCoreRuntime.setStateCallback { [weak self] rawJSON in
                self?.onSnapshotPush?(rawJSON)
            }
            offlineCoreActive = true
        }
    }

    func callOfflineCore(_ requestJSON: String) throws -> String {
        try ensureOfflineCoreInitialized()
        return ChakaCoreRuntime.call(requestJSON)
    }

    func shutdownOfflineCore() {
        let wasActive = stateQueue.sync { () -> Bool in
            guard offlineCoreActive else { return false }
            offlineCoreActive = false
            return true
        }
        if wasActive {
            // Go Disconnect() is synchronous and can take a while; never run
            // it on the caller's thread (status observer is on .main, and
            // connect actions run on @MainActor).
            DispatchQueue.global(qos: .userInitiated).async {
                ChakaCoreRuntime.shutdown()
            }
        }
    }

    func shutdownOfflineCoreAsync() async {
        let wasActive = stateQueue.sync { () -> Bool in
            guard offlineCoreActive else { return false }
            offlineCoreActive = false
            return true
        }
        guard wasActive else { return }
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                ChakaCoreRuntime.shutdown()
                continuation.resume()
            }
        }
    }

    func cachedSnapshot() -> StateSnapshot? {
        TunnelIPC.loadCachedSnapshot(in: dataDirectory)
    }

    private func savePreferences(_ target: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            target.saveToPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func reloadPreferences(_ target: NETunnelProviderManager) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            target.loadFromPreferences { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func registerObservers() {
        statusObserver = NotificationCenter.default.addObserver(
            forName: .NEVPNStatusDidChange,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self else { return }
            if let connection = notification.object as? NEVPNConnection {
                if connection.status == .connected || connection.status == .connecting {
                    self.shutdownOfflineCore()
                }
                self.onStatusChange?(connection.status)
            }
        }

        let name = CFNotificationName(TunnelIPC.stateChangedNotificationName(for: appGroupID) as CFString)
        let observer = Unmanaged.passUnretained(self).toOpaque()
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(),
            observer,
            { _, ptr, _, _, _ in
                guard let ptr else { return }
                let mgr = Unmanaged<TunnelManager>.fromOpaque(ptr).takeUnretainedValue()
                // Forward raw snapshot bytes; decoding happens once, off-main,
                // in AppStore. (Previously: file decode + re-encode here, then
                // a second decode on the main thread.)
                if let data = TunnelIPC.loadCachedSnapshotData(in: mgr.dataDirectory),
                   let raw = String(data: data, encoding: .utf8) {
                    mgr.onSnapshotPush?(raw)
                }
            },
            name.rawValue,
            nil,
            .deliverImmediately
        )
        darwinObserverRegistered = true
    }
}

/// Routes JSON-RPC v1 requests to `ChakaTunnel.appex` when connected, or to the
/// lazily initialized offline `ChakaCoreRuntime` inside the Host App when disconnected.
final class HybridIOSCoreTransport: CoreRPCTransport, @unchecked Sendable {
    private let tunnelManager: TunnelManager

    init(tunnelManager: TunnelManager) {
        self.tunnelManager = tunnelManager
    }

    func call(_ requestJSON: String) async throws -> String {
        let status = tunnelManager.currentStatus
        if status == .connected || status == .reasserting {
            return try await tunnelManager.sendProviderRPC(requestJSON)
        }
        if status == .connecting || status == .disconnecting {
            throw TunnelManagerError.tunnelTransitioning
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let response = try self.tunnelManager.callOfflineCore(requestJSON)
                    continuation.resume(returning: response)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
