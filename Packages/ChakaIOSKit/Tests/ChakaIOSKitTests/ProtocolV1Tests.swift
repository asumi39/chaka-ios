import XCTest
@testable import ChakaIOSKit

final class ProtocolV1Tests: XCTestCase {
    func testSnapshotDecodeAndSemanticEquality() throws {
        let raw = """
        {
          "connected": true,
          "trayState": "proxy_tailnet",
          "mode": "rule",
          "tunnelMode": "tun",
          "selectedNode": "🇯🇵DR-Hysteria2",
          "account": {
            "bound": true,
            "code": "alice",
            "baseUrl": "https://portal.example.invalid/sub/abc",
            "updateIntervalSecs": 3600,
            "quota": {
              "uploadBytes": 512,
              "downloadBytes": 512,
              "totalBytes": 4096,
              "expireUnix": 0
            },
            "dailyTraffic": [
              {"day": "2026-12-28", "uploadBytes": 100, "downloadBytes": 200}
            ]
          },
          "groups": [
            {
              "id": "jp_direct",
              "label": "Japan",
              "nodes": [
                {
                  "name": "🇯🇵DR-Hysteria2",
                  "title": "JP Hysteria2",
                  "region": "jp",
                  "tier": "direct",
                  "encrypted": true,
                  "delayMs": 140
                }
              ]
            }
          ],
          "tailnets": [
            {"id": "tn-1", "name": "Personal", "driver": "embedded", "acceptRoutes": true, "active": true, "ips": ["100.64.0.10"], "status": "running"}
          ],
          "activeTailnetId": "tn-1",
          "systemTailscaleAvailable": false,
          "updatedAtUnix": 100,
          "futureField": "ignored"
        }
        """.data(using: .utf8)!

        let snap = try JSONDecoder().decode(StateSnapshot.self, from: raw)
        XCTAssertTrue(snap.connected)
        XCTAssertEqual(snap.trayState, .proxyTailnet)
        XCTAssertEqual(snap.account.serviceHost, "portal.example.invalid")
        XCTAssertEqual(snap.account.quota.usedBytes, 1024)
        XCTAssertEqual(snap.account.quota.percentLabel, "25%")
        XCTAssertEqual(snap.activeTailnet?.ips?.first, "100.64.0.10")
        XCTAssertEqual(snap.selectedNodeItem?.countryCode, "JP")
        XCTAssertEqual(snap.selectedNodeItem?.isEncrypted, true)

        let ticked = StateSnapshot(
            connected: snap.connected,
            trayState: snap.trayState,
            mode: snap.mode,
            tunnelMode: snap.tunnelMode,
            tunPrivileged: snap.tunPrivileged,
            selectedNode: snap.selectedNode,
            account: snap.account,
            groups: snap.groups,
            tailnets: snap.tailnets,
            activeTailnetId: snap.activeTailnetId,
            systemTailscaleAvailable: snap.systemTailscaleAvailable,
            update: snap.update,
            announcement: snap.announcement,
            helper: snap.helper,
            lastError: snap.lastError,
            updatedAtUnix: 999
        )
        XCTAssertTrue(snap.isSemanticallyEqual(to: ticked))
    }

    func testAnnouncementAndUpdateValidation() {
        let now = ISO8601DateFormatter().date(from: "2026-12-28T12:00:00Z")!
        let valid = AnnouncementInfo(id: "a1", url: "https://notice.example.invalid/msg", expiresAt: "2026-12-28")
        XCTAssertNotNil(valid.validURL)
        XCTAssertFalse(valid.isExpired(now: now))

        let expired = AnnouncementInfo(id: "a2", url: "https://notice.example.invalid/msg", expiresAt: "2026-12-27")
        XCTAssertTrue(expired.isExpired(now: now))

        let insecure = AnnouncementInfo(id: "a3", url: "http://notice.example.invalid/msg")
        XCTAssertNil(insecure.validURL)

        XCTAssertEqual(ByteFormat.human(0), "0 B")
        XCTAssertEqual(ByteFormat.human(1024), "1.0 KB")
        XCTAssertTrue(Quota(uploadBytes: 100, downloadBytes: 200, totalBytes: 0).isUnlimited)

        let u = UpdateInfo(
            status: .updateAvailable,
            currentVersion: "0.1.0",
            latestVersion: "0.2.0",
            downloadUrl: "https://releases.example.invalid/app.ipa"
        )
        XCTAssertEqual(u.displayLatestVersion, "v0.2.0")
        XCTAssertEqual(u.actionURL?.absoluteString, "https://releases.example.invalid/app.ipa")
    }
}
