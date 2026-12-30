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

/// High-level action tags used when coordinating host app UI and tunnel extension state.
public enum TunnelControlAction: String, Codable, Sendable {
    case connect
    case disconnect
    case reconcile
}
