# iOS Readiness Checklist (Day-1 Invariants)

1. **Process Isolation**: `chaka-core` runs strictly inside `NEPacketTunnelProvider`; the SwiftUI app communicates solely via tiny JSON payloads (App Groups + Darwin notifications / `sendProviderMessage`).
2. **50 MB Jetsam Budget**: `chaka-core/mobile.ConfigureMobileMemory(28)` sets `debug.SetMemoryLimit(28 MiB)` and `debug.SetGCPercent(10)` at extension startup.
3. **App Group Container**: All core state paths are injected by the host (`group.xyz.asumi.chaka`); zero hardcoded global paths.
4. **Single-Active Tailnet & `.mrs` Rulesets**: Mutually exclusive Tailnet switching prevents duplicate `tsnet` stacks; Phase B backend `.mrs` binary rulesets cut rule-matching RAM sharply vs plain `.txt` lists.
5. **File-Descriptor TUN Handoff**: `mobile.Start(tunFd)` accepts the packet tunnel FD directly and shares `SwiftUI` view architecture with `chaka-macos`.
