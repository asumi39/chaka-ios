# chaka-ios

Native iOS client for **Chaka** (`SwiftUI`, `NEPacketTunnelProvider`, `SFSafariViewController`, `WKWebView`), embedding `ChakaCore.xcframework` built from `chaka-core/mobile`.

See [docs/IOS-READINESS.md](docs/IOS-READINESS.md) for the five Day-1 invariants protecting iOS viability under Apple's 50 MB Jetsam ceiling.

## Architecture

- **`Packages/ChakaIOSKit`**: Platform-neutral Swift Package (`ProtocolV1`, `LatencyTier`, `FlagCode`, trilingual `Localization`, tri-state `IOSPreferences`, `TunnelIPC`, `CoreClient`) covered by `swift test`.
- **`Sources/ChakaCoreRuntime`**: Thin dynamic wrapper framework (`APPLICATION_EXTENSION_API_ONLY = YES`) linking static `ChakaCore.xcframework` once inside `Chaka.app/Frameworks/` so `ChakaTunnel.appex` never duplicates the Go binary.
- **`Sources/ChakaTunnel`**: `NEPacketTunnelProvider` calling `ChakaCoreRuntime.configureMemory(28)`, configuring MTU `4064` + IPv4/IPv6/DNS, duplicating the `utun` FD via `dup()`, syncing snapshots via App Group + Darwin notification, and monitoring network transitions via `NWPathMonitor`.
- **`Sources/ChakaIOS`**: V2-2d Obsidian Indigo SwiftUI host app using `HybridIOSCoreTransport` (routes RPC over `sendProviderMessage` when VPN is active, or lazily in offline control-plane mode when disconnected, always shutting down offline core before starting the tunnel).

## Build & Test (macOS + Xcode 16 + XcodeGen)

```bash
set -euo pipefail

# 1. Run pure Swift unit tests (including trilingual key-set parity)
swift test --package-path Packages/ChakaIOSKit

# 2. Build ChakaCore.xcframework (ios + iossimulator, iOS 16.0+)
./scripts/build-core.sh

# 3. Build and package unsigned arm64 IPA + LF SHA256SUMS.txt
./scripts/package-unsigned-ipa.sh
```

## Plugging in an Apple Developer Account Later

No source edits are required to enable signed device / TestFlight builds:

1. Copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig` (gitignored).
2. Set `DEVELOPMENT_TEAM`, and optionally override `CHAKA_BUNDLE_ID` and `CHAKA_APP_GROUP` (with **Network Extensions -> Packet Tunnel** and **App Groups** enabled for both the host app and `.tunnel` identifiers).
3. Run `xcodegen generate` and open `Chaka.xcodeproj` in Xcode to sign and deploy.
