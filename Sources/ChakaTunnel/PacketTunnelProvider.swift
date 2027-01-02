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
/// - Immediately calls `ChakaCoreRuntime.configureMemory(36)` (`GOMEMLIMIT=36MiB`, `GOGC=25`,
///   `GOMAXPROCS<=2`) to stay beneath Apple's 50 MB Jetsam ceiling without GC thrashing.
/// - Duplicates (`dup`) the kernel `utun` file descriptor so `sing-tun` owns its copy safely
///   without triggering `EXC_GUARD` or double-closing `packetFlow`'s descriptor.
/// - Persists `state-snapshot.json` into the shared App Group container and broadcasts a
///   Darwin notification whenever the core snapshot changes.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private static let extensionBundleID = Bundle(for: PacketTunnelProvider.self).bundleIdentifier ?? "xyz.asumi.chaka.tunnel"
    private let logger = Logger(subsystem: extensionBundleID, category: "tunnel")
    private let rpcQueue = DispatchQueue(label: "\(extensionBundleID).rpc", qos: .userInitiated)
    private let appMessageQueue = DispatchQueue(label: "\(extensionBundleID).appmsg", qos: .userInitiated)
    private let pathQueue = DispatchQueue(label: "\(extensionBundleID).path", qos: .utility)

    private var pathMonitor: NWPathMonitor?
    private var lastPathFingerprint: String?
    private var reconcileWorkItem: DispatchWorkItem?
    private var lastReconcileAt: Date = .distantPast
    private var isTunnelRunning = false
    private let persistQueue = DispatchQueue(label: "\(extensionBundleID).persist", qos: .utility)
    private var pendingSnapshotJSON: String?
    private var lastPersistedSnapshotJSON: String?
    private var persistWorkItem: DispatchWorkItem?
    private var metricsTimer: DispatchSourceTimer?
    private var peakPhysFootprintBytes: Int64 = 0
    private var activeUtunName: String?
    private let diagLock = NSLock()
    private var appMsgCount: Int64 = 0
    private var pathReconcileCount: Int64 = 0
    private var snapshotPushCount: Int64 = 0
    private var prevSample: (
        uptime: TimeInterval,
        cpu: Double,
        numGC: Int64,
        tunInPkts: Int64,
        tunOutPkts: Int64,
        appMsgs: Int64
    )?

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

        rpcQueue.async { [weak self] in
            guard let self else {
                completionHandler(nil)
                return
            }
            if TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: dataDir) {
                let err = self.makeError(
                    code: 1003,
                    message: "VPN stopped after repeated unexpected restarts (iOS memory limit). Open Chaka to reconnect."
                )
                TunnelIPC.saveStartupStage("crash_loop_paused", in: dataDir)
                self.recordStartupFailure(err.localizedDescription, in: dataDir)
                completionHandler(err)
                return
            }
            TunnelIPC.saveTunnelError(nil, in: dataDir)
            TunnelIPC.saveStartupStage("init_core", in: dataDir)

            let baseYAMLURL = dataDir.appendingPathComponent("base.yaml")
            guard FileManager.default.fileExists(atPath: baseYAMLURL.path) else {
                let err = self.makeError(
                    code: 1000,
                    message: "No subscription config cached; sign in from the Chaka app first."
                )
                TunnelIPC.markTunnelStoppedCleanly(in: dataDir)
                self.recordStartupFailure(err.localizedDescription, in: dataDir)
                completionHandler(err)
                return
            }

            do {
                try ChakaCoreRuntime.initialize(
                    dataDir: dataDir.path,
                    memoryLimitMB: ChakaCoreRuntime.defaultIOSMemoryLimitMB
                )
                ChakaCoreRuntime.setStateCallback { [weak self] rawJSON in
                    self?.persistAndNotify(rawJSON: rawJSON)
                }
            } catch {
                TunnelIPC.markTunnelStoppedCleanly(in: dataDir)
                self.recordStartupFailure(error.localizedDescription, in: dataDir)
                ChakaCoreRuntime.shutdown()
                completionHandler(error)
                return
            }

            TunnelIPC.saveStartupStage("apply_network_settings", in: dataDir)
            let settings = self.buildNetworkSettings()
            self.setTunnelNetworkSettings(settings) { [weak self] settingsError in
                guard let self else {
                    completionHandler(settingsError)
                    return
                }
                if let settingsError {
                    self.logger.error("Failed to apply tunnel network settings: \(settingsError.localizedDescription, privacy: .public)")
                    TunnelIPC.markTunnelStoppedCleanly(in: dataDir)
                    self.recordStartupFailure(settingsError.localizedDescription, in: dataDir)
                    ChakaCoreRuntime.shutdown()
                    completionHandler(settingsError)
                    return
                }

                self.rpcQueue.async {
                    do {
                        TunnelIPC.saveStartupStage("discover_utun_fd", in: dataDir)
                        guard let utun = self.discoverUtunFileDescriptor() else {
                            throw self.makeError(code: 1001, message: "Could not locate utun file descriptor for Packet Tunnel.")
                        }
                        let dupedFD = dup(utun.fd)
                        guard dupedFD >= 0 else {
                            throw self.makeError(code: 1002, message: "dup(\(utun.fd)) failed with errno \(errno).")
                        }

                        TunnelIPC.saveStartupStage("start_core", in: dataDir)
                        try ChakaCoreRuntime.start(tunFd: Int64(dupedFD))

                        self.diagLock.lock()
                        self.activeUtunName = utun.name
                        self.diagLock.unlock()
                        TunnelIPC.saveTunnelError(nil, in: dataDir)
                        TunnelIPC.saveStartupStage("connected", in: dataDir)
                        self.isTunnelRunning = true
                        self.startPathMonitor()
                        self.startMetricsSampler()
                        completionHandler(nil)
                    } catch {
                        self.logger.error("ChakaCore startup failed: \(error.localizedDescription, privacy: .public)")
                        TunnelIPC.markTunnelStoppedCleanly(in: dataDir)
                        self.recordStartupFailure(error.localizedDescription, in: dataDir)
                        ChakaCoreRuntime.shutdown()
                        completionHandler(error)
                    }
                }
            }
        }
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("Stopping Chaka tunnel (reason: \(reason.rawValue))")
        stopPathMonitor()
        stopMetricsSampler()
        rpcQueue.async { [weak self] in
            self?.isTunnelRunning = false
            self?.diagLock.lock()
            self?.activeUtunName = nil
            self?.diagLock.unlock()
            ChakaCoreRuntime.shutdown()
            if let self {
                let dir = self.dataDirectory
                TunnelIPC.markTunnelStoppedCleanly(in: dir)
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
        diagLock.lock()
        appMsgCount += 1
        diagLock.unlock()
        // Dedicated serial queue: stays separate from rpcQueue (tunnel start/stop)
        // while bounding concurrency so bursts of host RPCs cannot flood GCD threads.
        appMessageQueue.async {
            let response = ChakaCoreRuntime.call(reqString)
            completionHandler?(response.data(using: .utf8))
        }
    }

    private func buildNetworkSettings() -> NEPacketTunnelNetworkSettings {
        // Use a dedicated non-DNS remote address because iOS excludes tunnelRemoteAddress
        // from the tunnel routes; matching tunDNSServer would bypass mihomo DNS hijacking.
        let settings = NEPacketTunnelNetworkSettings(tunnelRemoteAddress: TunnelIPC.tunRemoteAddress)
        settings.mtu = NSNumber(value: TunnelIPC.tunMTU)

        let ipv4 = NEIPv4Settings(
            addresses: [TunnelIPC.tunIPv4Address],
            subnetMasks: [TunnelIPC.tunIPv4Mask]
        )
        ipv4.includedRoutes = [NEIPv4Route.default()]
        // Never put 127.0.0.0/8 in excludedRoutes on iOS: excludedRoutes binds traffic to the
        // physical Wi-Fi/cellular interface instead of lo0. Exclude link-local, multicast, and broadcast.
        ipv4.excludedRoutes = [
            NEIPv4Route(destinationAddress: "169.254.0.0", subnetMask: "255.255.0.0"),
            NEIPv4Route(destinationAddress: "224.0.0.0", subnetMask: "240.0.0.0"),
            NEIPv4Route(destinationAddress: "255.255.255.255", subnetMask: "255.255.255.255"),
        ]
        settings.ipv4Settings = ipv4

        let ipv6 = NEIPv6Settings(
            addresses: [TunnelIPC.tunIPv6Address],
            networkPrefixLengths: [NSNumber(value: TunnelIPC.tunIPv6PrefixLength)]
        )
        ipv6.includedRoutes = [NEIPv6Route.default()]
        ipv6.excludedRoutes = [
            NEIPv6Route(destinationAddress: "fe80::", networkPrefixLength: 10),
            NEIPv6Route(destinationAddress: "ff00::", networkPrefixLength: 8),
        ]
        settings.ipv6Settings = ipv6

        let dns = NEDNSSettings(servers: [TunnelIPC.tunDNSServer])
        dns.matchDomains = [""]
        dns.matchDomainsNoSearch = true
        settings.dnsSettings = dns
        return settings
    }

    private func discoverUtunFileDescriptor() -> (fd: Int32, name: String)? {
        var rl = rlimit()
        var maxFD: Int32 = 1024
        if getrlimit(RLIMIT_NOFILE, &rl) == 0, rl.rlim_cur > 0 {
            let clamped = min(max(Int(rl.rlim_cur), 1024), 4096)
            maxFD = Int32(clamped)
        }
        var buf = [CChar](repeating: 0, count: Int(IFNAMSIZ) + 16)
        var found: (fd: Int32, name: String)?
        for fd: Int32 in 0..<maxFD {
            var len = socklen_t(buf.count)
            buf[0] = 0
            let rc = getsockopt(fd, 2 /* SYSPROTO_CONTROL */, 2 /* UTUN_OPT_IFNAME */, &buf, &len)
            if rc == 0 {
                let name = String(cString: buf)
                if name.hasPrefix("utun") {
                    found = (fd, name)
                }
            }
        }
        return found
    }

    private func recordStartupFailure(_ message: String, in dataDir: URL) {
        TunnelIPC.saveTunnelError(message, in: dataDir)
        if let cached = TunnelIPC.loadCachedSnapshot(in: dataDir) {
            let failed = StateSnapshot(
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
                lastError: message,
                updatedAtUnix: Int64(Date().timeIntervalSince1970)
            )
            TunnelIPC.saveCachedSnapshot(failed, in: dataDir)
        }
        postStateChangedNotification()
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

            // Connecting itself flaps the path (utun appears, DNS changes);
            // debounce longer and rate-limit reconciles so a path storm at
            // connect time cannot hammer the core + snapshot pushes.
            guard Date().timeIntervalSince(self.lastReconcileAt) > 10 else { return }
            self.reconcileWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isTunnelRunning else { return }
                self.lastReconcileAt = Date()
                self.diagLock.lock()
                self.pathReconcileCount += 1
                self.diagLock.unlock()
                DispatchQueue.global(qos: .utility).async {
                    ChakaCoreRuntime.reconcileNetwork()
                }
            }
            self.reconcileWorkItem = item
            self.pathQueue.asyncAfter(deadline: .now() + 3.0, execute: item)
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
        // Coalesce bursts (connect-time mutation storm): at most one
        // full-file write + Darwin notification per 500ms, latest wins,
        // identical payloads dropped. Runs off the core callback thread.
        persistQueue.async { [weak self] in
            guard let self else { return }
            if rawJSON == self.lastPersistedSnapshotJSON || rawJSON == self.pendingSnapshotJSON {
                return
            }
            self.pendingSnapshotJSON = rawJSON
            guard self.persistWorkItem == nil else { return }
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.persistQueue.async {
                    self.persistWorkItem = nil
                    guard let json = self.pendingSnapshotJSON else { return }
                    self.pendingSnapshotJSON = nil
                    self.lastPersistedSnapshotJSON = json
                    if let data = json.data(using: .utf8) {
                        TunnelIPC.saveCachedSnapshotData(data, in: self.dataDirectory)
                    }
                    self.diagLock.lock()
                    self.snapshotPushCount += 1
                    self.diagLock.unlock()
                    self.postStateChangedNotification()
                }
            }
            self.persistWorkItem = item
            self.persistQueue.asyncAfter(deadline: .now() + 0.5, execute: item)
        }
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

    // MARK: - Resource metrics sampler

    /// Samples phys_footprint (the jetsam metric), process CPU time and Go
    /// runtime counters every 5s into the App Group. If the extension is
    /// jetsam-killed or the phone overheats with no error, the last sample
    /// and the session peak survive for the host diagnostics page.
    private func startMetricsSampler() {
        stopMetricsSampler()
        peakPhysFootprintBytes = 0
        prevSample = nil
        diagLock.lock()
        appMsgCount = 0
        pathReconcileCount = 0
        snapshotPushCount = 0
        diagLock.unlock()
        let timer = DispatchSource.makeTimerSource(queue: persistQueue)
        timer.schedule(deadline: .now() + 2, repeating: 5)
        timer.setEventHandler { [weak self] in
            self?.sampleMetrics()
        }
        metricsTimer = timer
        timer.resume()
    }

    private func stopMetricsSampler() {
        metricsTimer?.cancel()
        metricsTimer = nil
    }

    private func sampleMetrics() {
        let nowUptime = ProcessInfo.processInfo.systemUptime

        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        let footprint = kr == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
        peakPhysFootprintBytes = max(peakPhysFootprintBytes, footprint)

        var usage = rusage()
        getrusage(RUSAGE_SELF, &usage)
        let cpu = Double(usage.ru_utime.tv_sec) + Double(usage.ru_utime.tv_usec) / 1_000_000
            + Double(usage.ru_stime.tv_sec) + Double(usage.ru_stime.tv_usec) / 1_000_000

        var uploadBytes: Int64 = 0
        var downloadBytes: Int64 = 0
        var connections: Int64 = 0
        var heapAlloc: Int64 = 0
        var heapSys: Int64 = 0
        var numGC: Int64 = 0
        var goroutines: Int64 = 0
        if let data = ChakaCoreRuntime.runtimeStatsJSON().data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            heapAlloc = (obj["heapAllocBytes"] as? NSNumber)?.int64Value ?? 0
            heapSys = (obj["heapSysBytes"] as? NSNumber)?.int64Value ?? 0
            numGC = (obj["numGC"] as? NSNumber)?.int64Value ?? 0
            goroutines = (obj["goroutines"] as? NSNumber)?.int64Value ?? 0
            uploadBytes = (obj["uploadBytes"] as? NSNumber)?.int64Value ?? 0
            downloadBytes = (obj["downloadBytes"] as? NSNumber)?.int64Value ?? 0
            connections = (obj["connections"] as? NSNumber)?.int64Value ?? 0
        }
        diagLock.lock()
        let utunName = activeUtunName
        let curAppMsgs = appMsgCount
        let curPathReconciles = pathReconcileCount
        let curSnapshotPushes = snapshotPushCount
        diagLock.unlock()
        let tun = Self.utunCounters(interfaceName: utunName)

        var intervalSecs: Double?
        var cpuPct: Double?
        var gcRate: Double?
        var inPktsRate: Double?
        var outPktsRate: Double?
        var appMsgRate: Double?
        if let prev = prevSample {
            let dt = nowUptime - prev.uptime
            if dt >= 0.5 {
                intervalSecs = dt
                cpuPct = max(0, (cpu - prev.cpu) / dt * 100.0)
                gcRate = max(0, Double(numGC - prev.numGC) / dt * 60.0)
                inPktsRate = max(0, Double(tun.inPackets - prev.tunInPkts) / dt)
                outPktsRate = max(0, Double(tun.outPackets - prev.tunOutPkts) / dt)
                appMsgRate = max(0, Double(curAppMsgs - prev.appMsgs) / dt * 60.0)
            }
        }
        prevSample = (nowUptime, cpu, numGC, tun.inPackets, tun.outPackets, curAppMsgs)

        TunnelIPC.saveTunnelMetrics(
            TunnelMetrics(
                updatedAtUnix: Int64(Date().timeIntervalSince1970),
                physFootprintBytes: footprint,
                peakPhysFootprintBytes: peakPhysFootprintBytes,
                cpuSeconds: cpu,
                goHeapAllocBytes: heapAlloc,
                goHeapSysBytes: heapSys,
                goNumGC: numGC,
                goGoroutines: goroutines,
                tunInPackets: tun.inPackets,
                tunOutPackets: tun.outPackets,
                tunInBytes: tun.inBytes,
                tunOutBytes: tun.outBytes,
                uploadBytes: uploadBytes,
                downloadBytes: downloadBytes,
                connections: connections,
                sampleIntervalSecs: intervalSecs,
                cpuPercent: cpuPct,
                gcPerMin: gcRate,
                tunInPktsPerSec: inPktsRate,
                tunOutPktsPerSec: outPktsRate,
                utunName: utunName,
                appMsgCount: curAppMsgs,
                appMsgPerMin: appMsgRate,
                pathReconcileCount: curPathReconciles,
                snapshotPushCount: curSnapshotPushes
            ),
            in: dataDirectory
        )
    }

    /// Read utun interface counters (getifaddrs AF_LINK if_data) scoped to
    /// Chaka's own utun interface when known, so unrelated system utun* traffic
    /// (iCloud Private Relay, IPSec, Continuity) does not pollute diagnostics.
    private static func utunCounters(interfaceName: String?) -> (inPackets: Int64, outPackets: Int64, inBytes: Int64, outBytes: Int64) {
        var result: (Int64, Int64, Int64, Int64) = (0, 0, 0, 0)
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return result }
        defer { freeifaddrs(ifaddr) }
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let cur = ptr {
            let name = String(cString: cur.pointee.ifa_name)
            let matches = interfaceName.map { name == $0 } ?? name.hasPrefix("utun")
            if matches,
               let addr = cur.pointee.ifa_addr,
               addr.pointee.sa_family == UInt8(AF_LINK),
               let dataPtr = cur.pointee.ifa_data {
                let data = dataPtr.assumingMemoryBound(to: if_data.self).pointee
                result.0 += Int64(data.ifi_ipackets)
                result.1 += Int64(data.ifi_opackets)
                result.2 += Int64(data.ifi_ibytes)
                result.3 += Int64(data.ifi_obytes)
            }
            ptr = cur.pointee.ifa_next
        }
        return result
    }

    private func makeError(code: Int, message: String) -> NSError {
        NSError(
            domain: Self.extensionBundleID,
            code: code,
            userInfo: [NSLocalizedDescriptionKey: message]
        )
    }
}
