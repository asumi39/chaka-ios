import ChakaCore
import Foundation

private final class StateCallbackProxy: NSObject, MobileStateCallbackProtocol {
    private let handler: @Sendable (String) -> Void

    init(handler: @escaping @Sendable (String) -> Void) {
        self.handler = handler
    }

    func onState(_ snapshotJSON: String?) {
        guard let snapshotJSON, !snapshotJSON.isEmpty else { return }
        handler(snapshotJSON)
    }
}

/// Shared dynamic wrapper around the static `ChakaCore.xcframework` Go engine.
/// Embedded once in `Chaka.app/Frameworks/ChakaCoreRuntime.framework` and linked by
/// `ChakaTunnel.appex` without duplicating the ~30 MB Go binary.
public enum ChakaCoreRuntime {
    public static let defaultIOSMemoryLimitMB: Int64 = MobileDefaultIOSMemoryLimitMB

    private static let lock = NSLock()
    private static var activeProxy: StateCallbackProxy?

    public static func configureMemory(_ limitMB: Int64 = defaultIOSMemoryLimitMB) {
        MobileConfigureMobileMemory(limitMB)
    }

    public static func initialize(dataDir: String, memoryLimitMB: Int64 = defaultIOSMemoryLimitMB) throws {
        var err: NSError?
        MobileInit(dataDir, memoryLimitMB, &err)
        if let err {
            throw err
        }
    }

    public static func setStateCallback(_ handler: (@Sendable (String) -> Void)?) {
        lock.lock()
        defer { lock.unlock() }
        guard let handler else {
            activeProxy = nil
            MobileSetCallback(nil)
            return
        }
        let proxy = StateCallbackProxy(handler: handler)
        activeProxy = proxy
        MobileSetCallback(proxy)
    }

    public static func start(tunFd: Int64) throws {
        var err: NSError?
        MobileStart(tunFd, &err)
        if let err {
            throw err
        }
    }

    public static func stop() {
        MobileStop()
    }

    public static func reconcileNetwork() {
        MobileReconcileNetwork()
    }

    public static func prefetchAssets(timeoutSeconds: Int64 = 8) {
        var err: NSError?
        MobilePrefetchAssets(timeoutSeconds, &err)
    }

    public static func shutdown() {
        lock.lock()
        activeProxy = nil
        lock.unlock()
        MobileSetCallback(nil)
        MobileShutdown()
    }

    public static func call(_ requestJSON: String) -> String {
        MobileCall(requestJSON)
    }

    public static func runtimeStatsJSON() -> String {
        MobileRuntimeStatsJSON()
    }
}
