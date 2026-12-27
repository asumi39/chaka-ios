import NetworkExtension
import os.log

/// Reserved NEPacketTunnelProvider skeleton for Chaka iOS.
///
/// Day-1 invariants:
/// - Runs `ChakaCore.xcframework` exclusively inside this extension process.
/// - Immediately calls `MobileConfigureMobileMemory(28)` to stay beneath Apple's 50 MB Jetsam ceiling.
/// - Uses App Group container path for persisted account metadata and isolated `tsnet` state dirs.
final class PacketTunnelProvider: NEPacketTunnelProvider {
    private let logger = Logger(subsystem: "xyz.asumi.chaka.tunnel", category: "tunnel")
    private let appGroupID = "group.xyz.asumi.chaka"

    override func startTunnel(options: [String: NSObject]?, completionHandler: @escaping (Error?) -> Void) {
        let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
        logger.info("Starting Chaka tunnel (container: \(containerURL?.path ?? "missing", privacy: .public))")
        // M4: MobileConfigureMobileMemory(28); MobileInit(containerURL.path, 28); MobileStart(tunFd)
        completionHandler(nil)
    }

    override func stopTunnel(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        logger.info("Stopping Chaka tunnel (reason: \(reason.rawValue))")
        // M4: MobileStop()
        completionHandler()
    }
}
