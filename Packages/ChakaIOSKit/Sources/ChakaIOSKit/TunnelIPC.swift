import Foundation

/// Shared constants and App Group persistence helpers between the Chaka iOS Host App
/// and the `ChakaTunnel` Network Extension process.
public enum TunnelIPC {
    public static let defaultAppGroupID = "group.xyz.asumi.chaka"
    public static let stateChangedNotification = "xyz.asumi.chaka.stateChanged"
    public static let snapshotFileName = "state-snapshot.json"
    public static let accountFileName = "account.json"
    public static let tunnelErrorFileName = "tunnel-last-error.txt"
    public static let tunnelStageFileName = "tunnel-startup-stage.txt"
    public static let tunnelActiveSessionFileName = "tunnel-active-session.txt"
    public static let tunnelUncleanRestartsFileName = "tunnel-unclean-restarts.txt"
    public static let tunnelMetricsFileName = "tunnel-metrics.json"

    public static func stateChangedNotificationName(for appGroupID: String) -> String {
        let trimmed = appGroupID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return stateChangedNotification
        }
        let base = trimmed.hasPrefix("group.") ? String(trimmed.dropFirst("group.".count)) : trimmed
        let normalized = base.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !normalized.isEmpty else {
            return stateChangedNotification
        }
        return "\(normalized).stateChanged"
    }

    // Virtual TUN addressing matching `chaka-core/overlay` mobile FD handoff mode.
    // Keep tunRemoteAddress distinct from tunDNSServer because iOS excludes
    // tunnelRemoteAddress from the VPN tunnel route table.
    public static let tunRemoteAddress = "127.0.0.1"
    public static let tunIPv4Address = "172.19.0.1"
    public static let tunIPv4Mask = "255.255.255.252"
    public static let tunIPv6Address = "fdfe:dcba:9876::1"
    public static let tunIPv6PrefixLength = 126
    public static let tunDNSServer = "172.19.0.2"
    public static let tunMTU = 4064

    public static func resolveAppGroupID(bundle: Bundle = .main) -> String {
        if let raw = bundle.object(forInfoDictionaryKey: "ChakaAppGroup") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty && !trimmed.hasPrefix("$(") {
                return trimmed
            }
        }
        return defaultAppGroupID
    }

    /// Returns the shared App Group container directory when entitled, falling back cleanly
    /// to Application Support on unsigned Simulator / ad-hoc development runs.
    public static func resolveDataDirectory(
        appGroupID: String = defaultAppGroupID,
        fileManager: FileManager = .default
    ) -> URL {
        if let groupURL = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroupID) {
            let dataDir = groupURL.appendingPathComponent("Chaka", isDirectory: true)
            try? fileManager.createDirectory(at: dataDir, withIntermediateDirectories: true)
            return dataDir
        }
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        let fallback = base.appendingPathComponent("Chaka", isDirectory: true)
        try? fileManager.createDirectory(at: fallback, withIntermediateDirectories: true)
        return fallback
    }

    public static func hasPersistedAccount(in dataDirectory: URL, fileManager: FileManager = .default) -> Bool {
        fileManager.fileExists(atPath: dataDirectory.appendingPathComponent(accountFileName).path)
    }

    public static func saveTunnelError(
        _ message: String?,
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        saveTextFile(message, named: tunnelErrorFileName, in: dataDirectory, fileManager: fileManager)
    }

    public static func loadTunnelError(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) -> String? {
        loadTextFile(named: tunnelErrorFileName, in: dataDirectory, fileManager: fileManager)
    }

    public static func saveStartupStage(
        _ stage: String?,
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        saveTextFile(stage, named: tunnelStageFileName, in: dataDirectory, fileManager: fileManager)
    }

    public static func loadStartupStage(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) -> String? {
        loadTextFile(named: tunnelStageFileName, in: dataDirectory, fileManager: fileManager)
    }

    /// Detects repeated unclean restarts (e.g. Jetsam SIGKILL before stopTunnel)
    /// and trips a circuit breaker so On-Demand cannot respawn in a hot loop.
    @discardableResult
    public static func recordTunnelStartAndCheckCrashLoop(
        in dataDirectory: URL,
        now: TimeInterval = Date().timeIntervalSince1970,
        windowSeconds: TimeInterval = 90,
        maxUncleanStarts: Int = 3,
        fileManager: FileManager = .default
    ) -> Bool {
        let activeURL = dataDirectory.appendingPathComponent(tunnelActiveSessionFileName)
        let hadUncleanSession = fileManager.fileExists(atPath: activeURL.path)

        let raw = loadTextFile(named: tunnelUncleanRestartsFileName, in: dataDirectory, fileManager: fileManager) ?? ""
        var timestamps: [TimeInterval] = raw
            .split(whereSeparator: { $0.isNewline })
            .compactMap { TimeInterval($0.trimmingCharacters(in: .whitespaces)) }
            .filter { now - $0 <= windowSeconds && $0 <= now + 5 }

        if hadUncleanSession {
            timestamps.append(now)
            let serialized = timestamps.map { String(format: "%.3f", $0) }.joined(separator: "\n")
            saveTextFile(serialized, named: tunnelUncleanRestartsFileName, in: dataDirectory, fileManager: fileManager)
        } else if !raw.isEmpty {
            let serialized = timestamps.map { String(format: "%.3f", $0) }.joined(separator: "\n")
            saveTextFile(serialized.isEmpty ? nil : serialized, named: tunnelUncleanRestartsFileName, in: dataDirectory, fileManager: fileManager)
        }

        if timestamps.count >= maxUncleanStarts {
            saveTextFile(nil, named: tunnelActiveSessionFileName, in: dataDirectory, fileManager: fileManager)
            return true
        }

        saveTextFile("1", named: tunnelActiveSessionFileName, in: dataDirectory, fileManager: fileManager)
        return false
    }

    public static func markTunnelStoppedCleanly(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        saveTextFile(nil, named: tunnelActiveSessionFileName, in: dataDirectory, fileManager: fileManager)
    }

    public static func resetCrashLoopGuard(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        saveTextFile(nil, named: tunnelActiveSessionFileName, in: dataDirectory, fileManager: fileManager)
        saveTextFile(nil, named: tunnelUncleanRestartsFileName, in: dataDirectory, fileManager: fileManager)
    }

    private static func saveTextFile(
        _ content: String?,
        named fileName: String,
        in dataDirectory: URL,
        fileManager: FileManager
    ) {
        let target = dataDirectory.appendingPathComponent(fileName)
        let trimmed = content?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty {
            try? fileManager.removeItem(at: target)
            return
        }
        try? fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let tmp = dataDirectory.appendingPathComponent(fileName + ".tmp")
        do {
            try Data(trimmed.utf8).write(to: tmp, options: [.atomic])
            if fileManager.fileExists(atPath: target.path) {
                _ = try? fileManager.replaceItemAt(target, withItemAt: tmp)
            } else {
                try fileManager.moveItem(at: tmp, to: target)
            }
        } catch {
            try? fileManager.removeItem(at: tmp)
        }
    }

    private static func loadTextFile(
        named fileName: String,
        in dataDirectory: URL,
        fileManager: FileManager
    ) -> String? {
        let target = dataDirectory.appendingPathComponent(fileName)
        guard fileManager.fileExists(atPath: target.path),
              let data = try? Data(contentsOf: target),
              let text = String(data: data, encoding: .utf8) else {
            return nil
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    public static func saveCachedSnapshot(
        _ snapshot: StateSnapshot,
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        if let raw = try? JSONEncoder().encode(snapshot) {
            saveCachedSnapshotData(raw, in: dataDirectory, fileManager: fileManager)
        }
    }

    public static func saveCachedSnapshotData(
        _ data: Data,
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        try? fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let target = dataDirectory.appendingPathComponent(snapshotFileName)
        let tmp = dataDirectory.appendingPathComponent(snapshotFileName + ".tmp")
        do {
            try data.write(to: tmp, options: [.atomic])
            if fileManager.fileExists(atPath: target.path) {
                _ = try? fileManager.replaceItemAt(target, withItemAt: tmp)
            } else {
                try fileManager.moveItem(at: tmp, to: target)
            }
        } catch {
            try? fileManager.removeItem(at: tmp)
        }
    }

    public static func loadCachedSnapshotData(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) -> Data? {
        let target = dataDirectory.appendingPathComponent(snapshotFileName)
        guard fileManager.fileExists(atPath: target.path) else { return nil }
        return try? Data(contentsOf: target)
    }

    public static func loadCachedSnapshot(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) -> StateSnapshot? {
        let target = dataDirectory.appendingPathComponent(snapshotFileName)
        guard fileManager.fileExists(atPath: target.path),
              let data = try? Data(contentsOf: target) else {
            return nil
        }
        return try? JSONDecoder().decode(StateSnapshot.self, from: data)
    }
}

/// One extension-process resource sample, written by the packet tunnel every
/// few seconds into the App Group so the host app can show quantitative
/// jetsam/heat evidence (phys_footprint peak, CPU time, Go heap/GC) even
/// after the extension was killed without an error.
public struct TunnelMetrics: Codable, Sendable, Equatable {
    public var updatedAtUnix: Int64
    public var physFootprintBytes: Int64
    public var peakPhysFootprintBytes: Int64
    public var cpuSeconds: Double
    public var goHeapAllocBytes: Int64
    public var goHeapSysBytes: Int64
    public var goNumGC: Int64
    public var goGoroutines: Int64
    // v0.1.7 packet-path counters (optional for older samples): utun
    // interface totals from getifaddrs plus mihomo proxied bytes/live
    // connections. A traffic loop shows packets/bytes climbing fast idle.
    public var tunInPackets: Int64?
    public var tunOutPackets: Int64?
    public var tunInBytes: Int64?
    public var tunOutBytes: Int64?
    public var uploadBytes: Int64?
    public var downloadBytes: Int64?
    public var connections: Int64?
    // Interval-delta rate metrics and control-plane counters (optional for
    // backward compatibility with older samples) to isolate CPU/GC/IPC/packet
    // storms without ambiguity.
    public var sampleIntervalSecs: Double?
    public var cpuPercent: Double?
    public var gcPerMin: Double?
    public var tunInPktsPerSec: Double?
    public var tunOutPktsPerSec: Double?
    public var utunName: String?
    public var appMsgCount: Int64?
    public var appMsgPerMin: Double?
    public var pathReconcileCount: Int64?
    public var snapshotPushCount: Int64?

    public init(
        updatedAtUnix: Int64,
        physFootprintBytes: Int64,
        peakPhysFootprintBytes: Int64,
        cpuSeconds: Double,
        goHeapAllocBytes: Int64,
        goHeapSysBytes: Int64,
        goNumGC: Int64,
        goGoroutines: Int64,
        tunInPackets: Int64? = nil,
        tunOutPackets: Int64? = nil,
        tunInBytes: Int64? = nil,
        tunOutBytes: Int64? = nil,
        uploadBytes: Int64? = nil,
        downloadBytes: Int64? = nil,
        connections: Int64? = nil,
        sampleIntervalSecs: Double? = nil,
        cpuPercent: Double? = nil,
        gcPerMin: Double? = nil,
        tunInPktsPerSec: Double? = nil,
        tunOutPktsPerSec: Double? = nil,
        utunName: String? = nil,
        appMsgCount: Int64? = nil,
        appMsgPerMin: Double? = nil,
        pathReconcileCount: Int64? = nil,
        snapshotPushCount: Int64? = nil
    ) {
        self.updatedAtUnix = updatedAtUnix
        self.physFootprintBytes = physFootprintBytes
        self.peakPhysFootprintBytes = peakPhysFootprintBytes
        self.cpuSeconds = cpuSeconds
        self.goHeapAllocBytes = goHeapAllocBytes
        self.goHeapSysBytes = goHeapSysBytes
        self.goNumGC = goNumGC
        self.goGoroutines = goGoroutines
        self.tunInPackets = tunInPackets
        self.tunOutPackets = tunOutPackets
        self.tunInBytes = tunInBytes
        self.tunOutBytes = tunOutBytes
        self.uploadBytes = uploadBytes
        self.downloadBytes = downloadBytes
        self.connections = connections
        self.sampleIntervalSecs = sampleIntervalSecs
        self.cpuPercent = cpuPercent
        self.gcPerMin = gcPerMin
        self.tunInPktsPerSec = tunInPktsPerSec
        self.tunOutPktsPerSec = tunOutPktsPerSec
        self.utunName = utunName
        self.appMsgCount = appMsgCount
        self.appMsgPerMin = appMsgPerMin
        self.pathReconcileCount = pathReconcileCount
        self.snapshotPushCount = snapshotPushCount
    }
}

extension TunnelIPC {
    public static func saveTunnelMetrics(
        _ metrics: TunnelMetrics,
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) {
        guard let raw = try? JSONEncoder().encode(metrics) else { return }
        try? fileManager.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
        let target = dataDirectory.appendingPathComponent(tunnelMetricsFileName)
        let tmp = dataDirectory.appendingPathComponent(tunnelMetricsFileName + ".tmp")
        do {
            try raw.write(to: tmp, options: [.atomic])
            if fileManager.fileExists(atPath: target.path) {
                _ = try? fileManager.replaceItemAt(target, withItemAt: tmp)
            } else {
                try fileManager.moveItem(at: tmp, to: target)
            }
        } catch {
            try? fileManager.removeItem(at: tmp)
        }
    }

    public static func loadTunnelMetrics(
        in dataDirectory: URL,
        fileManager: FileManager = .default
    ) -> TunnelMetrics? {
        let target = dataDirectory.appendingPathComponent(tunnelMetricsFileName)
        guard let data = try? Data(contentsOf: target) else { return nil }
        return try? JSONDecoder().decode(TunnelMetrics.self, from: data)
    }
}

/// High-level action tags used when coordinating host app UI and tunnel extension state.
public enum TunnelControlAction: String, Codable, Sendable {
    case connect
    case disconnect
    case reconcile
}
