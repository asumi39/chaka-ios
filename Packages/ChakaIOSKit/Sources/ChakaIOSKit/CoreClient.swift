import Foundation

/// Transport abstraction allowing `CoreClient` to talk either to `ChakaTunnel.appex`
/// via `sendProviderMessage` (connected) or directly to `ChakaCoreRuntime` (offline).
public protocol CoreRPCTransport: Sendable {
    func call(_ requestJSON: String) async throws -> String
}

/// Typed async JSON-RPC v1 client covering all 20 methods exposed by `chaka-core/ipc`.
public final class CoreClient: @unchecked Sendable {
    private let transport: any CoreRPCTransport
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(transport: any CoreRPCTransport) {
        self.transport = transport
    }

    public func getVersion() async throws -> VersionInfo {
        try await invoke(method: "core.version", params: EmptyParams())
    }

    public func fetchState() async throws -> StateSnapshot {
        try await invoke(method: "state.get", params: EmptyParams())
    }

    public func bindAccount(input: String) async throws -> StateSnapshot {
        try await invoke(method: "account.bind", params: BindAccountParams(input: input))
    }

    public func refreshAccount() async throws -> StateSnapshot {
        try await invoke(method: "account.refresh", params: EmptyParams())
    }

    public func unbindAccount() async throws -> StateSnapshot {
        try await invoke(method: "account.unbind", params: EmptyParams())
    }

    public func connect() async throws -> StateSnapshot {
        try await invoke(method: "proxy.connect", params: EmptyParams())
    }

    public func disconnect() async throws -> StateSnapshot {
        try await invoke(method: "proxy.disconnect", params: EmptyParams())
    }

    public func setMode(mode: ProxyMode? = nil, tunnelMode: TunnelMode? = nil) async throws -> StateSnapshot {
        try await invoke(method: "proxy.setMode", params: SetModeParams(mode: mode, tunnelMode: tunnelMode))
    }

    public func selectNode(node: String, group: String = ProtocolV1.defaultProxyGroup) async throws -> StateSnapshot {
        try await invoke(method: "proxy.selectNode", params: SelectNodeParams(group: group, node: node))
    }

    public func testDelays(url: String? = nil, nodes: [String]? = nil) async throws -> DelayReport {
        try await invoke(method: "proxy.testDelays", params: TestDelaysParams(url: url, nodes: nodes))
    }

    public func reconcileNetwork() async throws -> StateSnapshot {
        try await invoke(method: "network.reconcile", params: EmptyParams())
    }

    public func listTailnets() async throws -> TailnetListResult {
        try await invoke(method: "tailnet.list", params: EmptyParams())
    }

    public func addEmbeddedTailnet(_ params: AddEmbeddedTailnetParams) async throws -> TailnetProfile {
        try await invoke(method: "tailnet.addEmbedded", params: params)
    }

    public func startTailnetLogin(_ params: StartTailnetLoginParams) async throws -> TailnetProfile {
        try await invoke(method: "tailnet.startLogin", params: params)
    }

    public func cancelTailnetLogin(id: String) async throws -> StateSnapshot {
        try await invoke(method: "tailnet.cancelLogin", params: TailnetIDParams(id: id))
    }

    public func removeTailnet(id: String) async throws -> TailnetListResult {
        try await invoke(method: "tailnet.remove", params: TailnetIDParams(id: id))
    }

    public func switchTailnet(id: String) async throws -> StateSnapshot {
        try await invoke(method: "tailnet.switch", params: TailnetIDParams(id: id))
    }

    public func disconnectTailnet() async throws -> StateSnapshot {
        try await invoke(method: "tailnet.disconnect", params: EmptyParams())
    }

    public func setTailnetOptions(_ params: TailnetOptionsParams) async throws -> TailnetProfile {
        try await invoke(method: "tailnet.setOptions", params: params)
    }

    public func runDiag() async throws -> DiagResult {
        try await invoke(method: "diag.run", params: EmptyParams())
    }

    public func checkUpdate(_ params: CheckUpdateParams) async throws -> UpdateInfo {
        try await invoke(method: "update.check", params: params)
    }

    public func setUpdateConfig(_ params: SetUpdateConfigParams) async throws -> UpdateInfo {
        try await invoke(method: "update.setConfig", params: params)
    }

    public func tailLogs(
        afterSeq: UInt64? = nil,
        limit: Int? = 200,
        level: String? = nil,
        source: String? = nil
    ) async throws -> LogsResult {
        try await invoke(
            method: "logs.tail",
            params: LogsTailParams(afterSeq: afterSeq, limit: limit, level: level, source: source)
        )
    }

    public func clearLogs() async throws -> OKResult {
        try await invoke(method: "logs.clear", params: EmptyParams())
    }

    public func setLogLevel(_ level: String) async throws -> LogLevelResult {
        try await invoke(method: "logs.setLevel", params: LogsSetLevelParams(level: level))
    }

    public func shutdown() async throws -> OKResult {
        try await invoke(method: "core.shutdown", params: EmptyParams())
    }

    public func decodeSnapshot(_ rawJSON: String) -> StateSnapshot? {
        guard let data = rawJSON.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(StateSnapshot.self, from: data)
    }

    /// Decode a pushed snapshot off the caller's executor (AppStore is @MainActor;
    /// a full node list must not decode on the main thread).
    public func decodeSnapshotOffMain(_ rawJSON: String) async -> StateSnapshot? {
        await Task.detached(priority: .userInitiated) {
            guard let data = rawJSON.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(StateSnapshot.self, from: data)
        }.value
    }

    private func invoke<P: Encodable, R: Decodable>(method: String, params: P) async throws -> R {
        let req = RPCRequest(method: method, params: params)
        let reqData = try encoder.encode(req)
        guard let reqString = String(data: reqData, encoding: .utf8) else {
            throw RPCError(code: "encode_error", message: "Failed to encode RPC request for \(method)")
        }
        let respString = try await transport.call(reqString)
        guard let respData = respString.data(using: .utf8) else {
            throw RPCError(code: "decode_error", message: "Invalid UTF-8 RPC response for \(method)")
        }
        // Callers are often @MainActor (AppStore); decode the full snapshot
        // (all node groups) off the main thread.
        let response = try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(RPCResponse<R>.self, from: respData)
        }.value
        if let err = response.error {
            throw err
        }
        guard let result = response.result else {
            throw RPCError(code: "empty_result", message: "Core returned empty result for \(method)")
        }
        return result
    }
}
