# AGENTS.md — chaka-ios · Agent Handoff Handbook

`chaka-ios` is the reserved native iOS client repository for **Chaka** (`SwiftUI` + `NEPacketTunnelProvider`), prepared from Day 1 to integrate `ChakaCore.xcframework` exported by `chaka-core/mobile`.

> Any AI agent taking over this repository should read this file together with [`docs/IOS-READINESS.md`](docs/IOS-READINESS.md), `chaka-core/AGENTS.md`, `chaka-core/docs/ARCHITECTURE.md`, and `chaka-core/docs/DESIGN-SYSTEM.md`. No prior chat history is required.

## Ecosystem Map

| Repository | Visibility | Stack | Status |
| --- | --- | --- | --- |
| `asumi39/chaka-core` | Public (MIT) | Go 1.24 · `mihomo v1.19.36` · `sing-tun@v0.4.30` | **Production · `v0.1.0`** |
| `asumi39/chaka-macos` | Public (MIT) | SwiftPM · SwiftUI · AppKit · WKWebView | **Production · `v0.1.0`** |
| `asumi39/chaka-windows` | Public (MIT) | .NET 8 · WinUI 3 (`ARM64` + `x64`) · WebView2 · Inno Setup 6 | **Preview · `v0.1.0`** |
| `asumi39/chaka-linux` | Public (MIT) | Rust · GTK4 / Libadwaita · systemd | Scaffold |
| `asumi39/chaka-android` | Public (MIT) | Kotlin · Jetpack Compose · VpnService | **Preview · `v0.1.0`** |
| `asumi39/chaka-ios` | Public (MIT) | SwiftUI · `NEPacketTunnelProvider` | **Reserved scaffold (not yet released)** |

## Shared Product Principles & Non-Negotiable Invariants

- **"Less is More" minimalism** + **V2-2d Obsidian Indigo** palette (`#0E1320` canvas, `#161E31` surface, `#7B9CFF` accent), Chakana emblem, and intentional country flag emojis.
- **Zero hardcoded service domains**: Never embed private backend hostnames, IPs, or tokens in public code, tests, docs, or release notes. All runtime configuration, sync intervals, and announcements come from backend live runtime JSON.
- **Five Day-1 iOS invariants** (see [`docs/IOS-READINESS.md`](docs/IOS-READINESS.md)):
  1. **Process isolation**: Run `chaka-core` strictly inside `NEPacketTunnelProvider`; communicate with the SwiftUI host app only via small JSON payloads (App Groups + `sendProviderMessage`).
  2. **50 MB Jetsam ceiling**: Call `mobile.ConfigureMobileMemory(28)` (`debug.SetMemoryLimit(28 MiB)`, `debug.SetGCPercent(10)`) immediately at extension startup.
  3. **App Group container**: Inject all state paths from `group.xyz.asumi.chaka`; never hardcode global paths.
  4. **Single-active Tailnet & `.mrs` rulesets**: Mutually exclusive `tsnet` stacks and binary `.mrs` rulesets minimize peak RAM.
  5. **Direct FD TUN handoff**: Pass the packet tunnel file descriptor directly to `mobile.Start(tunFd)`.
- **4-tier HTTPS latency color scale**: `< 300 ms` green `#3ECF8E`, `300–699 ms` amber `#F0B429`, `700–1199 ms` warm orange `#F0883E`, `>= 1200 ms` / timeout red `#EF7A82`.
- **Trilingual UI**: `en`, `zh-Hans`, `zh-Hant` with key-set parity tests.

## Current Repository Layout

- `Sources/ChakaTunnel/PacketTunnelProvider.swift`: Initial `NEPacketTunnelProvider` stub.
- `Assets/AppIcon-1024.png`: V2-2d opaque 1024×1024 AppIcon.
- `docs/IOS-READINESS.md`: Day-1 architectural invariants checklist.

## Known Pitfalls & Notes

- Never weaken the 50 MB Jetsam budget or introduce duplicate `tsnet` instances inside the Network Extension.
- When building `ChakaCore.xcframework` with `gomobile bind`, keep the Go runtime dependencies lean and test real peak RSS inside an actual device extension (Simulator does not enforce iOS Jetsam limits).
- Share SwiftUI views, `ProtocolV1`, `Localization`, and `ChakaTheme` design tokens with `chaka-macos` wherever platform APIs allow.

## Current Status & Parity Roadmap

- **Current status**: Reserved scaffold + V2-2d AppIcon (`b2783df`). No Xcode project or release yet.
- **Next steps**:
  1. Create Xcode / XcodeGen project with host app + `ChakaTunnel` Network Extension target and App Group entitlement `group.xyz.asumi.chaka`.
  2. Build and embed `ChakaCore.xcframework` from `chaka-core/mobile`.
  3. Reuse `chaka-macos` Obsidian Indigo UI architecture, `ASWebAuthenticationSession` for Tailscale OAuth, `WKWebView` H5 announcement modal, and trilingual localization.
