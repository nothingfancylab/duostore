import Foundation
import MCP
import Synchronization

/// Answers one request through a fresh SDK `Server` and stateless transport. A new `Server` per request
/// because the SDK refuses a second `initialize` on one instance.
struct SDKBridge {
    let router: ToolRouter
    let serverName: String
    let version: String
    let deadline: Duration

    func answer(_ request: MCP.HTTPRequest, client: String) async -> MCP.HTTPResponse {
        let server = Server(name: serverName, version: version, capabilities: .init(tools: .init(listChanged: false)))
        await server.withMethodHandler(ListTools.self) { _ in
            let tools = await router.visibleTools().map(tool)
            return ListTools.Result(tools: tools)
        }
        await server.withMethodHandler(CallTool.self) { parameters in
            let arguments = convert(Value.object(parameters.arguments ?? [:]), to: JSONValue.self) ?? .object([:])
            // The client is the registered name, never anything the caller sent.
            let outcome = await router.call(parameters.name, arguments: arguments, client: client)
            return CallTool.Result(
                content: [.text(text: outcome.text, annotations: nil, _meta: nil)],
                isError: outcome.isError
            )
        }
        let transport = StatelessHTTPServerTransport()
        do {
            try await server.start(transport: transport)
        } catch {
            return .error(statusCode: 500, .internalError("Could not start"))
        }
        // A request the SDK never answers (for example a malformed id) must not hang: stopping the
        // server ends the wait, and the caller gets a bare 500.
        let expired = Mutex(false)
        let timer = Task {
            try? await Task.sleep(for: deadline)
            guard !Task.isCancelled else { return }
            expired.withLock { $0 = true }
            await server.stop()
        }
        let response = await transport.handleRequest(request)
        timer.cancel()
        await server.stop()
        return expired.withLock { $0 } ? .error(statusCode: 500, .internalError("Timed out")) : response
    }

    private func tool(_ descriptor: ToolDescriptor) -> Tool {
        Tool(
            name: descriptor.name,
            description: descriptor.summary,
            inputSchema: convert(descriptor.inputSchema, to: Value.self) ?? .object([:]),
            annotations: Tool.Annotations(readOnlyHint: !descriptor.writes)
        )
    }

    /// Both value types are plain JSON, so a round trip through JSON converts one into the other.
    private func convert<To: Decodable>(_ value: some Encodable, to _: To.Type) -> To? {
        guard let data = try? JSONEncoder().encode(value) else { return nil }
        return try? JSONDecoder().decode(To.self, from: data)
    }
}
