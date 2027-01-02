# iOS Readiness Checklist (Day-1 Invariants)

1. **Process Isolation**: `chaka-core` runs strictly inside `NEPacketTunnelProvider`; the SwiftUI app communicates solely via tiny JSON payloads (App Groups + Darwin notifications / `sendProviderMessage`).
2. **50 MB Jetsam Budget**: `chaka-core/mobile.ConfigureMobileMemory(36)` sets `debug.SetMemoryLimit(36 MiB)`, `debug.SetGCPercent(50)`, and caps `runtime.GOMAXPROCS(2)` on iOS at extension startup (avoiding GC thrashing while leaving headroom for non-Go Mach/Swift/ObjC pages). The Host App uses a 128 MiB soft cap (`memoryLimitMB: 128`) and frees OS heap pages via `FreeOSMemory()` on handoff.
3. **App Group Container**: All core state paths and Darwin notifications are derived dynamically from the configured App Group (`ChakaAppGroup` Info.plist key, default `group.xyz.asumi.chaka`); zero hardcoded private identifiers or global paths.
4. **Single-Active Tailnet & `.mrs` Rulesets**: Mutually exclusive Tailnet switching prevents duplicate `tsnet` stacks; Phase B backend `.mrs` binary rulesets cut rule-matching RAM sharply vs plain `.txt` lists.
5. **File-Descriptor TUN Handoff**: `mobile.Start(tunFd)` accepts the packet tunnel FD directly and shares `SwiftUI` view architecture with `chaka-macos`.
6. **App Store / TestFlight Compliance**: `PrivacyInfo.xcprivacy` is bundled in `Chaka`, `ChakaTunnel`, and `ChakaCoreRuntime`, and `ITSAppUsesNonExemptEncryption` is set to `false` in `Sources/ChakaIOS/Info.plist`. Signed Cloud-Managed TestFlight builds are driven by `scripts/archive-and-export.sh --cloud-signing --upload`.
