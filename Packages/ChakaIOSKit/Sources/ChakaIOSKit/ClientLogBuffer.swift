import Foundation

/// Bounded, thread-safe in-memory ring buffer for client-side diagnostic logs.
public final class ClientLogBuffer: @unchecked Sendable {
    private static let seqNamespaceBase: UInt64 = 1_000_000_000
    private static let maxMessageLen = 1024

    private let capacity: Int
    private let lock = NSLock()
    private var entries: [LogEntry] = []
    private var seq: UInt64 = 0

    public init(capacity: Int = 300) {
        self.capacity = max(1, capacity)
    }

    public func append(level: String, message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let clipped = trimmed.count > Self.maxMessageLen
            ? String(trimmed.prefix(Self.maxMessageLen - 3)) + "..."
            : trimmed
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let ts = formatter.string(from: Date())
        let normLevel = Self.normalizeLevel(level)

        lock.lock()
        defer { lock.unlock() }
        seq += 1
        entries.append(LogEntry(seq: Self.seqNamespaceBase + seq, time: ts, level: normLevel, source: "client", message: clipped))
        if entries.count > capacity {
            entries.removeFirst(entries.count - capacity)
        }
    }

    public func snapshot() -> [LogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return entries
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        entries.removeAll()
    }

    private static func normalizeLevel(_ raw: String) -> String {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "debug": return "debug"
        case "warn", "warning": return "warn"
        case "error", "err": return "error"
        default: return "info"
        }
    }
}
