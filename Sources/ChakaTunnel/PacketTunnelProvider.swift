import ChakaCoreRuntime
import ChakaIOSKit
import Darwin
import Foundation
import Network
import NetworkExtension
import os.log

/// NEPacketTunnelProvider hosting `ChakaCore` inside the isolated iOS extension process.
///
/// Day-1 invariants:
/// - Immediately calls `ChakaCoreRuntime.configureMemory(28)` (`GOMEMLIMIT=28MiB`, `GOGC=10`)
///   to stay beneath Apple's 50 MB Jetsam ceiling.
/// - Duplicates (`dup`) the kernel `utun` file descriptor so `sing-tun` owns its copy safely
///   without triggering `EXC_GUARD` or double-closing `packetFlow`'s descriptor.
/// - Persists `state-snapshot.json` into the shared App Group container and broadcasts a
///   Darwin notification whenever the core snapshot changes.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let extensionBundleID = Bundle(for: PacketTunnelProvider.self).bundleIdentifier ?? "xyz.asumi.chaka.tunnel"
    private let logger = Logger(subsystem: extensionBundleID, category: "tunnel")
    private let rpcQueue = DispatchQueue(label: "\(extensionBundleID).rpc", qos: .userInitiated)
    private let pathQueue = DispatchQueue(label: "\(extensionBundleID).path", qos: .utility)

    private var pathMonitor: NWPathMonitor?
    private var lastPathFingerprint: String?
    private var reconcileWorkItem: DispatchWorkItem?
    private var isTunnelRunning = false

    private var appGroupID: String {
        TunnelIPC.resolveAppGroupID(bundle: Bundle(for: Self.self))
    }

    private var dataDirectory: URL {
        TunnelIPC.resolveDataDirectory(appGroupID: appGroupID)
    }

    override init() {
        ChakaCoreRuntime.configureMemory(ChakaCoreRuntime.defaultIOSMemoryLimitMB)
        super.init()
    }

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        ChakaCoreRuntime.configureMemory(ChakaCoreRuntime.defaultIOSMemoryLimitMB)
        let dataDir = dataDirectory
        logger.info("Starting Chaka tunnel (container: \(dataDir.path, privacy: .public))")

        let settings = buildNetworkSettings()
        setTunnelNetworkSettings(settings) { [weak self] settingsError in
            guard let self else {
                completionHandler(settingsError)
                return
            }
            if let settingsError {
                self.logger.error("Failed to apply tunnel network settings: \(settingsError.localizedDescription, privacy: .public)")
                completionHandler(settingsError)
                return
            }

            self.rpcQueue.async {
                do {
                    try ChakaCoreRuntime.initialize(
                        dataDir: dataDir.path,
                        memoryLimitMB: ChakaCoreRuntime.defaultIOSMemoryLimitMB
                    )
                    ChakaCoreRuntime.setStateCallback { [weak self] rawJSON in
                        self?.persistAndNotify(rawJSON: rawJSON)
                    }

                    guard let rawFD = self.discoverUtunFileDescriptor() else {
                        throw self.makeError(code: 1001, message: "Could not locate utun file descriptor for Packet Tunnel.")
                    }
                    let dupedFD = dup(rawFD)
                    guard dupedFD >= 0 else {
                        throw self.makeError(code: 1002, message: "dup(\(rawFD)) failed with errno \(errno).")
                    }

                    do {
                        try ChakaCoreRuntime.start(tunFd: Int64(dupedFD))
                    } catch {
                        close(dupedFD)
                        throw error
                    }

                    self.isTunnelRunning = true
                    self.startPathMonitor()
                    completionHandler(nil)
                } catch {
                    self.logger.error("ChakaCore startup failed: \(error.localizedDescription, privacy: .public)")
                    ChakaCoreRuntime.shutdown()
                    completionHandler(error)
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("Stopping Chaka tunnel (reason: \(reason.rawValue))")
        stopPathMonitor()
        rpcQueue.async { [weak self] in
            self?.isTunnelRunning = false
            ChakaCoreRuntime.shutdown()
            if let self {
                let dir = self.dataDirectory
                if let cached = TunnelIPC.loadCachedSnapshot(in: dir) {
                    let offline = StateSnapshot(
                        connected: false,
                        trayState: .off,
                        mode: cached.mode,
                        tunnelMode: cached.tunnelMode,
                        tunPrivileged: cached.tunPrivileged,
                        selectedNode: cached.selectedNode,
                        account: cached.account,
                        groups: cached.groups,
                        tailnets: cached.tailnets,
                        activeTailnetId: cached.activeTailnetId,
                        systemTailscaleAvailable: cached.systemTailscaleAvailable,
                        update: cached.update,
                        announcement: cached.announcement,
                        helper: cached.helper,
                        lastError: cached.lastError,
                        updatedAtUnix: Int64(Date().timeIntervalSince1970)
                    )
                    TunnelIPC.saveCachedSnapshot(offline, in: dir)
                }
                self.postStateChangedNotification()
            }
            completionHandler()
        }
    }

    override func handleAppMessage(_ messageData: Data, completionHandler: ((Data?) -> Void)?) {
        guard let reqString = String(data: messageData, encoding: .utf8) else {
            completionHandler?(nil)
            return
        }
        rpcQueue.async {
            let response = ChakaCoreRuntime.call(reqString)
            completionHandler?(response.data(using: .utf8))
        }
    }

    private func buildNetworkSettings() -> NEPacketTunnelNetworkSettings {
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: TunnelIPC.tunDNSServer)
        settings.mtu = NSNumber(value: TunnelIPC.tunMTU)

        let ipv4 = NEIPv4Settings(
            addresses: [TunnelIPC.tunIPv4Address],
            subnetMasks: [TunnelIPC.tunIPv4Mask]
        )
        ipv4.includedRoutes = [NEIPv4Route.default()]
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "127.0.0.0", subnetMask: "255.0.0.0"),
            NEIPv4Route(destinationAddress: "169.254.0.0", subnetMask: "255.255.0.0"),
        ]
        settings.ipv4Settings = ipv4

        let ipv6 = NEIPv6Settings(
            addresses: [TunnelIPC.tunIPv6Address],
            networkPrefixLengths: [NSNumber(value: TunnelIPC.tunIPv6PrefixLength)]
        )
        ipv6.includedRoutes = [NEIPv6Route.default()]
        settings.ipv6Settings = ipv6

        let dns = NEDNSSettings(servers: [TunnelIPC.tunDNSServer])
        dns.matchDomains = [""]
        settings.dnsSettings = dns
        return settings
    }

    private func discoverUtunFileDescriptor() -> Int32? {
        if let fdNum = packetFlow.value(forKeyPath: "socket.fileDescriptor") as? NSNumber {
            let fd = fdNum.int32Value
            if fd >= 0 && isUtunDescriptor(fd) {
                return fd
            }
        }
        var buf = [CChar](repeating: 0, count: Int(IFNAMSIZ) + 16)
        for fd: Int32 in 0..<1024 {
            var len = socklen_t(buf.count)
            let rc = getsockopt(fd, 2 /* SYSPROTO_CONTROL */, 2 /* UTUN_OPT_IFNAME */, &buf, &len)
            if rc == 0 {
                let name = String(cString: buf)
                if name.hasPrefix("utun") {
                    return fd
                }
            }
        }
        return nil
    }

    private func isUtunDescriptor(_ fd: Int32) -> Bool {
        var buf = [CChar](repeating: 0, count: Int(IFNAMSIZ) + 16)
        var len = socklen_t(buf.count)
        let rc = getsockopt(fd, 2 /* SYSPROTO_CONTROL */, 2 /* UTUN_OPT_IFNAME */, &buf, &len)
        guard rc == 0 else { return false }
        return String(cString: buf).hasPrefix("utun")
    }

    private func startPathMonitor() {
        stopPathMonitor()
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self, self.isTunnelRunning else { return }
            let physical = path.availableInterfaces
                .filter { $0.type != .other && $0.type != .loopback }
                .map { "\($0.name):\($0.type)" }
                .sorted()
                .joined(separator: ",")
            let fingerprint = "\(path.status)|\(physical)"
            if self.lastPathFingerprint == nil {
                self.lastPathFingerprint = fingerprint
                return
            }
            guard fingerprint != self.lastPathFingerprint else { return }
            self.lastPathFingerprint = fingerprint

            self.reconcileWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isTunnelRunning else { return }
                self.rpcQueue.async {
                    ChakaCoreRuntime.reconcileNetwork()
                }
            }
            self.reconcileWorkItem = item
            self.pathQueue.asyncAfter(deadline: .now() + 1.0, execute: item)
        }
        monitor.start(queue: pathQueue)
        pathMonitor = monitor
    }

    private func stopPathMonitor() {
        reconcileWorkItem?.cancel()
        reconcileWorkItem = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        lastPathFingerprint = nil
    }

    private func persistAndNotify(rawJSON: String) {
        if let data = rawJSON.data(using: .utf8) {
            TunnelIPC.saveCachedSnapshotData(data, in: dataDirectory)
        }
        postStateChangedNotification()
    }

    private func postStateChangedNotification() {
        let name = CFNotificationName(TunnelIPC.stateChangedNotificationName(for: appGroupID) as CFString)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            name,
            nil,
            nil,
            true
        )
    }

    private func makeError(code: Int, message: String) -> NSError {
        NSError(
            domain: Self.extensionBundleID,
            code: code,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
