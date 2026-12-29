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
}
