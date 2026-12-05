@testable import DuostoreMCP
import Foundation
import Testing

private func makeServer(_ range: ClosedRange<Int>) -> MCPHTTPServer {
    let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
    return MCPHTTPServer(router: Harness().router, tokens: tokens, portRange: range, version: "1")
}

/// One real request, so the connection closes and leaves the port with closing connections behind.
private func touch(_ port: Int) async throws {
    var request = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/mcp")!)
    request.httpMethod = "POST"
    request.httpBody = Data("{}".utf8)
    let (_, response) = try await URLSession(configuration: .ephemeral).data(for: request)
    #expect((response as? HTTPURLResponse)?.statusCode == 401)
}

@Suite(.serialized) struct MCPHTTPServerRestartTests {
    /// Clients are set up with one address: turning the server off and on keeps the port, also after use.
    @Test func restartAfterARealRequestReturnsTheSamePort() async throws {
        let server = makeServer(18903 ... 18905)
        let first = try await server.start()
        try await touch(first)
        await server.stop()
        #expect(await server.boundPort() == nil)
        let again = try await server.start()
        #expect(again == first)
        await server.stop()
    }

    @Test func aPreferredFreePortWinsOverTheFirst() async throws {
        let server = makeServer(18906 ... 18908)
        await server.prefer(port: 18907)
        #expect(try await server.start() == 18907)
        await server.stop()
    }
}
