import ChakaCoreRuntime
import ChakaIOSKit
import Foundation
import NetworkExtension

enum TunnelManagerError: LocalizedError {
    case simulatorUnsupported
    case managerUnavailable
    case tunnelNotConnected
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .simulatorUnsupported:
            return "Packet Tunnel VPN requires a signed physical iOS device."
        case .managerUnavailable:
            return "VPN configuration is unavailable."
        case .tunnelNotConnected:
            return "VPN tunnel is not connected."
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

    func ensureManager(connectOnDemand: Bool, hasBoundAccount: Bool) async throws -> NETunnelProviderManager {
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
        target.protocolConfiguration = proto
        target.localizedDescription = "Chaka"
        target.isEnabled = true

        let shouldDemand = connectOnDemand && hasBoundAccount
        target.isOnDemandEnabled = shouldDemand
        if shouldDemand {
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
        let shouldDemand = enabled && hasBoundAccount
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

    func startTunnel(connectOnDemand: Bool, hasBoundAccount: Bool) async throws {
        #if targetEnvironment(simulator)
        throw TunnelManagerError.simulatorUnsupported
        #else
        // Release offline host-app core ownership before launching the isolated extension.
        shutdownOfflineCore()

        let mgr = try await ensureManager(connectOnDemand: connectOnDemand, hasBoundAccount: hasBoundAccount)
        try mgr.connection.startVPNTunnel()
        #endif
    }

    func stopTunnel() async {
        #if !targetEnvironment(simulator)
        guard let mgr = await loadManager() else { return }
        mgr.connection.stopVPNTunnel()
        #endif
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
                memoryLimitMB: ChakaCoreRuntime.defaultIOSMemoryLimitMB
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
            ChakaCoreRuntime.shutdown()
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
                if let snap = mgr.cachedSnapshot(),
                   let data = try? JSONEncoder().encode(snap),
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
        if tunnelManager.currentStatus == .connected || tunnelManager.currentStatus == .reasserting {
            return try await tunnelManager.sendProviderRPC(requestJSON)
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
