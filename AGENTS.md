# AGENTS.md — chaka-ios · Agent Handoff Handbook

`chaka-ios` is the native iOS client for **Chaka** (`SwiftUI`, `NEPacketTunnelProvider`, `SFSafariViewController`, `WKWebView`), embedding `ChakaCore.xcframework` exported by `chaka-core/mobile`.

> Any AI agent taking over this repository should read this file together with [`docs/IOS-READINESS.md`](docs/IOS-READINESS.md), `chaka-core/AGENTS.md`, `chaka-core/docs/ARCHITECTURE.md`, and `chaka-core/docs/DESIGN-SYSTEM.md`. No prior chat history is required.

## Ecosystem Map

| Repository | Visibility | Stack | Status |
| --- | --- | --- | --- |
| `asumi39/chaka-core` | Public (MIT) | Go 1.24 · `mihomo v1.19.36` · `sing-tun@v0.4.30` | **Production · `v0.2.0`** |
| `asumi39/chaka-macos` | Public (MIT) | SwiftPM · SwiftUI · AppKit · WKWebView | **Production · `v0.2.0`** |
| `asumi39/chaka-windows` | Public (MIT) | .NET 8 · WinUI 3 (`ARM64` + `x64`) · WebView2 · Inno Setup 6 | **Preview · `v0.2.0`** |
| `asumi39/chaka-linux` | Public (MIT) | Rust · GTK4 / Libadwaita · systemd | Scaffold |
| `asumi39/chaka-android` | Public (MIT) | Kotlin · Jetpack Compose · VpnService | **Preview · `v0.2.0`** |
| `asumi39/chaka-ios` | Public (MIT) | SwiftUI · `NEPacketTunnelProvider` | **Preview · `v0.2.0`** |

## Shared Product Principles & Non-Negotiable Invariants

- **"Less is More" minimalism** + **V2-2d Obsidian Indigo** palette (`#0E1320` canvas, `#161D2E` surface, `#4E77CE`/`#6E96E8` accent, `#41D1E0` glacier), Chakana emblem, and intentional country flag emojis.
- **Versioning policy**: Major/minor bumps (`X.Y.0`) are full-stack feature updates synchronized across all repositories; patch bumps (`X.Y.Z`) are per-repo bug fixes and do **not** bump unrelated repositories. Client CI / `build-core.sh` checks validate major.minor (`X.Y.*`) compatibility against `chaka-core`.
- **Zero hardcoded service domains**: Never embed private backend hostnames, IPs, or tokens in public code, tests, docs, or release notes. All runtime configuration, sync intervals, update feeds, and announcements come from backend live runtime JSON.
- **Five Day-1 iOS invariants** (see [`docs/IOS-READINESS.md`](docs/IOS-READINESS.md)):
  1. **Process isolation**: Run `chaka-core` strictly inside `NEPacketTunnelProvider` while VPN is active; communicate with the SwiftUI host app via `sendProviderMessage` + App Group `state-snapshot.json` + Darwin notification. Always call `ChakaCoreRuntime.shutdown()` in the host app before starting the tunnel.
  2. **50 MB Jetsam ceiling**: Call `ChakaCoreRuntime.configureMemory(36)` (`debug.SetMemoryLimit(36 MiB)`, `debug.SetGCPercent(50)`, `GOMAXPROCS<=2` on iOS) immediately in `PacketTunnelProvider.init()` and `startTunnel`. The Host App uses a 128 MiB soft cap (`memoryLimitMB: 128`) and frees OS heap pages via `FreeOSMemory()` on handoff.
  3. **App Group container**: Inject all state paths from `group.xyz.asumi.chaka` (with safe Application Support fallback for unsigned Simulator builds).
  4. **Single-active Tailnet & `.mrs` rulesets**: Mutually exclusive `tsnet` stacks and binary `.mrs` rulesets minimize peak RAM.
  5. **Duplicated FD TUN handoff**: `PacketTunnelProvider` calls `dup(rawFd)` before passing the descriptor into `ChakaCoreRuntime.start(tunFd:)` (MTU `4064`), avoiding double-close / `EXC_GUARD`.
- **Single-embed runtime framework**: Link static `Frameworks/ChakaCore.xcframework` into dynamic `ChakaCoreRuntime.framework` (`embed: false`), embed `ChakaCoreRuntime.framework` once in `Chaka.app/Frameworks/`, and link it (`embed: false`) from `ChakaTunnel.appex`.
- **4-tier HTTPS latency color scale**: `< 300 ms` green `#3ECF8E`, `300–699 ms` amber `#F0B429`, `700–1199 ms` warm orange `#F0883E`, `>= 1200 ms` / timeout red `#EF7A82`.
- **Trilingual UI**: `en`, `zh-Hans`, `zh-Hant` with automated key-set parity tests (`LocalizationTests`).
- **Post-sign-in startup defaults**: `connectOnDemand` uses tri-state persistence (`IOSPreferences`) — off before sign-in, auto-enabled once after sign-in when unset, and always respecting explicit user toggles.

## Repository Layout

- `Packages/ChakaIOSKit/`: Pure Swift package (`ProtocolV1`, `LatencyTier`, `FlagCode`, `Localization`, `IOSPreferences`, `TunnelIPC`, `CoreClient`) + `ChakaIOSKitTests`.
- `Sources/ChakaCoreRuntime/`: Shared dynamic wrapper around `ChakaCore.xcframework` (`APPLICATION_EXTENSION_API_ONLY = YES`).
- `Sources/ChakaTunnel/`: `PacketTunnelProvider`, `Info.plist`, `ChakaTunnel.entitlements`.
- `Sources/ChakaIOS/`: `App/ChakaIOSApp`, `Services/{TunnelManager,IOSPlatform,AppStore}`, `DesignSystem/{ChakaTheme,ChakanaEmblem}`, `Components/{PriorityBannerView,DailyActivityStrip}`, `Screens/{BootstrapView,SignInView,DashboardView,SettingsSheetView,AddTailnetSheetView,AnnouncementSheetView}`.
- `Resources/Assets.xcassets/`: V2-2d `AppIcon`, `AccentColor` (`#4E77CE`), `LaunchBackground` (`#0E1320`).
- `Config/`: `Signing.xcconfig` (unsigned-friendly defaults) + `Signing.local.xcconfig.example` (future Developer Team drop-in).
- `project.yml`: XcodeGen spec targeting iOS 16.0+.
- `scripts/`: `build-core.sh` (`gomobile bind -target=ios,iossimulator`), `package-unsigned-ipa.sh` (unsigned `arm64` `.ipa` + LF `SHA256SUMS.txt`).
- `.github/workflows/ci.yml`: Runs `swift test`, builds `ChakaCore.xcframework`, verifies iOS Simulator Debug build, packages unsigned `arm64` `.ipa`, and publishes tagged GitHub Releases.

## Build & Verification Commands

```bash
set -euo pipefail
swift test --package-path Packages/ChakaIOSKit
./scripts/build-core.sh
./scripts/package-unsigned-ipa.sh
```

## Known Pitfalls & Notes

- Keep `Package.swift` under `Packages/ChakaIOSKit/` (never at repo root) so XcodeGen + Xcode avoid circular local package resolution.
- Pin `golang.org/x/mobile` to `v0.0.0-20250606033058-a2a15c67f36f` (`GOTOOLCHAIN=local`) so `chaka-core/go.mod` stays at `go 1.24`.
- Always use iOS 16-compatible 1-parameter `.onChange(of:)` closures and `ObservableObject`.
- Never place `127.0.0.0/8` in `NEIPv4Settings.excludedRoutes` on iOS (`excludedRoutes` binds traffic to the physical interface instead of `lo0`).
- When adding an Apple Developer account, copy `Config/Signing.local.xcconfig.example` to `Config/Signing.local.xcconfig`, fill `DEVELOPMENT_TEAM`, and regenerate via `xcodegen generate`.

## Current Status & Next Steps

- **Current status**: `0.2.0` (build `11`) on `main` (paired with `chaka-core v0.2.0`) — adds the hidden real-time **Debug Console** (`DebugConsoleSheetView`, `ClientLogBuffer`, `logs.tail`/`logs.clear`/`logs.setLevel`, `RuntimeStats`, 5-tap version row trigger in Settings → Updates, auto-reset to `warn` core level on close, trilingual l10n), consolidates extension/host diagnostic metrics out of Settings → Network into the Debug Console, and retains all `v0.1.9` low-memory/thermal/feedback-storm fixes (`ConfigureMobileMemory(36)`, `GOGC=50`, `GOMAXPROCS<=2`, Host App `128 MiB` soft cap, flat `LazyVStack`, off-main snapshot decode with coalescing).
- **Next steps**:
  - Continue monitoring real-device TestFlight metrics on iPhone/iPad (idle/streaming thermals, peak RSS inside `ChakaTunnel.appex`, hidden Debug Console live logs, Tailscale OAuth, `NWPathMonitor` transitions, and Connect on Demand).
