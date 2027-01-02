import XCTest
@testable import ChakaIOSKit

private final class MockRPCTransport: CoreRPCTransport, @unchecked Sendable {
    var lastRequestJSON: String?
    var responseJSON: String

    init(responseJSON: String) {
        self.responseJSON = responseJSON
    }

    func call(_ requestJSON: String) async throws -> String {
        lastRequestJSON = requestJSON
        return responseJSON
    }
}

final class TunnelIPCTests: XCTestCase {
    func testAtomicSnapshotPersistence() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("chaka-ipc-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let snap = StateSnapshot(
            connected: true,
            trayState: .proxy,
            mode: .rule,
            tunnelMode: .tun,
            selectedNode: "JP-1",
            account: AccountInfo(bound: true, code: "bob")
        )
        TunnelIPC.saveCachedSnapshot(snap, in: tmp)
        let loaded = TunnelIPC.loadCachedSnapshot(in: tmp)
        XCTAssertEqual(loaded?.connected, true)
        XCTAssertEqual(loaded?.selectedNode, "JP-1")
        XCTAssertEqual(loaded?.account.code, "bob")
    }

    func testCoreClientEncodesAndDecodesRPC() async throws {
        let mock = MockRPCTransport(
            responseJSON: """
            {"id":"1","version":"1.0","result":{"coreVersion":"0.1.0","protocolVersion":"1.0","minMihomoVersion":"v1.19.36","kernelMode":"mihomo/v1.19.36"}}
            """
        )
        let client = CoreClient(transport: mock)
        let ver = try await client.getVersion()
        XCTAssertEqual(ver.coreVersion, "0.1.0")
        XCTAssertEqual(ver.protocolVersion, "1.0")
        XCTAssertTrue(mock.lastRequestJSON?.contains("\"method\":\"core.version\"") == true)

        mock.responseJSON = """
        {"id":"2","version":"1.0","error":{"code":"not_initialized","message":"call mobile.Init first"}}
        """
        do {
            _ = try await client.fetchState()
            XCTFail("Expected RPCError")
        } catch let err as RPCError {
            XCTAssertEqual(err.code, "not_initialized")
        }
    }

    func testStateChangedNotificationNameAndResolveAppGroupID() {
        XCTAssertEqual(
            TunnelIPC.stateChangedNotificationName(for: "group.xyz.asumi.chaka"),
            "xyz.asumi.chaka.stateChanged"
        )
        XCTAssertEqual(
            TunnelIPC.stateChangedNotificationName(for: "group.com.example.chaka"),
            "com.example.chaka.stateChanged"
        )
        XCTAssertEqual(
            TunnelIPC.stateChangedNotificationName(for: "com.example.chaka"),
            "com.example.chaka.stateChanged"
        )
        XCTAssertEqual(
            TunnelIPC.stateChangedNotificationName(for: "   "),
            TunnelIPC.stateChangedNotification
        )
        XCTAssertEqual(
            TunnelIPC.stateChangedNotificationName(for: "group."),
            TunnelIPC.stateChangedNotification
        )
        XCTAssertEqual(
            TunnelIPC.resolveAppGroupID(),
            TunnelIPC.defaultAppGroupID
        )
    }

    func testTunRemoteAddressDistinctFromDNS() {
        XCTAssertEqual(TunnelIPC.tunRemoteAddress, "127.0.0.1")
        XCTAssertNotEqual(TunnelIPC.tunRemoteAddress, TunnelIPC.tunDNSServer)
    }

    func testDiagnosticPersistenceAndClearing() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("chaka-diag-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        XCTAssertNil(TunnelIPC.loadTunnelError(in: tmp))
        XCTAssertNil(TunnelIPC.loadStartupStage(in: tmp))

        TunnelIPC.saveTunnelError("  startup failed  ", in: tmp)
        TunnelIPC.saveStartupStage("init_core", in: tmp)
        XCTAssertEqual(TunnelIPC.loadTunnelError(in: tmp), "startup failed")
        XCTAssertEqual(TunnelIPC.loadStartupStage(in: tmp), "init_core")

        TunnelIPC.saveTunnelError("updated error", in: tmp)
        XCTAssertEqual(TunnelIPC.loadTunnelError(in: tmp), "updated error")

        TunnelIPC.saveTunnelError(nil, in: tmp)
        TunnelIPC.saveStartupStage("", in: tmp)
        XCTAssertNil(TunnelIPC.loadTunnelError(in: tmp))
        XCTAssertNil(TunnelIPC.loadStartupStage(in: tmp))
    }

    func testMakeSharedPreferencesInitializes() {
        let prefs = IOSPreferences.makeShared()
        XCTAssertEqual(prefs.language, prefs.language)
    }

    func testCrashLoopCircuitBreaker() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("chaka-loop-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        // Repeated clean start/stop cycles must never trip the circuit breaker.
        for i in 0..<5 {
            let t = TimeInterval(1_000 + i)
            XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: t))
            TunnelIPC.markTunnelStoppedCleanly(in: tmp)
        }

        // Unclean restarts (active session left behind) trip on the 3rd consecutive unclean restart.
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_000)) // clean start
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_010)) // unclean #1
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_020)) // unclean #2
        XCTAssertTrue(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_030))  // unclean #3 -> trip

        // Expired timestamps outside the 90s window must not trip the breaker.
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_200))

        // Reset clears all active/restart state immediately.
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_210)) // unclean #1
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_220)) // unclean #2
        TunnelIPC.resetCrashLoopGuard(in: tmp)
        XCTAssertFalse(TunnelIPC.recordTunnelStartAndCheckCrashLoop(in: tmp, now: 2_230))
    }
}

extension TunnelIPCTests {
    func testTunnelMetricsRoundTrip() {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("chaka-metrics-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let m = TunnelMetrics(
            updatedAtUnix: 1_800_000_000,
            physFootprintBytes: 40_000_000,
            peakPhysFootprintBytes: 47_000_000,
            cpuSeconds: 123.5,
            goHeapAllocBytes: 30_000_000,
            goHeapSysBytes: 36_000_000,
            goNumGC: 999,
            goGoroutines: 210,
            tunInPackets: 1200,
            tunOutPackets: 900,
            tunInBytes: 512_000,
            tunOutBytes: 256_000,
            uploadBytes: 128_000,
            downloadBytes: 384_000,
            connections: 6,
            sampleIntervalSecs: 5.0,
            cpuPercent: 4.5,
            gcPerMin: 12.0,
            tunInPktsPerSec: 3.2,
            tunOutPktsPerSec: 2.1,
            utunName: "utun4",
            appMsgCount: 15,
            appMsgPerMin: 6.0,
            pathReconcileCount: 1,
            snapshotPushCount: 3
        )
        TunnelIPC.saveTunnelMetrics(m, in: tmp)
        XCTAssertEqual(TunnelIPC.loadTunnelMetrics(in: tmp), m)
    }
}
