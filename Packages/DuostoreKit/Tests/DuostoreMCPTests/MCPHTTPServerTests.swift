import Darwin
@testable import DuostoreMCP
import Foundation
import Testing

private struct CallResult {
    let outcome: JSONValue
    let isError: Bool
}

private struct RawReply {
    let status: Int
    let headers: String
    let body: String
}

/// A loopback server on its own port range per test, so the tests never share a port.
private struct Fixture {
    let server: MCPHTTPServer
    let tokens: TokenStore
    let harness: Harness
    let token: String
    let port: Int

    static func start(
        _ range: ClosedRange<Int>, client: String = "Registered", deadline: Duration = .seconds(30)
    ) async throws -> Fixture {
        let harness = Harness()
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
        let server = MCPHTTPServer(
            router: harness.router, tokens: tokens, portRange: range, serverName: "duostore", version: "1.2.3",
            requestDeadline: deadline
        )
        let token = try await tokens.create(named: client)
        let port = try await server.start()
        return Fixture(server: server, tokens: tokens, harness: harness, token: token, port: port)
    }

    func rpc(_ method: String, _ params: [String: JSONValue] = [:], id: Int = 1) async throws -> JSONValue {
        let body: JSONValue = ["jsonrpc": "2.0", "id": .number(Double(id)), "method": .string(method),
                               "params": .object(params)]
        let (status, data) = try await post(Data(body.encodedString().utf8))
        #expect(status == 200)
        return try JSONDecoder().decode(JSONValue.self, from: data)
    }

    func post(_ body: Data, token: String? = nil, host: String = "127.0.0.1") async throws -> (Int, Data) {
        var request = URLRequest(url: URL(string: "http://\(host):\(port)/mcp")!)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token ?? self.token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        return ((response as? HTTPURLResponse)?.statusCode ?? 0, data)
    }

    func call(_ tool: String, _ arguments: [String: JSONValue]) async throws -> CallResult {
        let reply = try await rpc("tools/call", ["name": .string(tool), "arguments": .object(arguments)])
        let result = try #require(reply["result"])
        let text = try #require(result["content"]?.arrayValue?.first?["text"]?.stringValue)
        // An error is a plain sentence; a success is the JSON envelope.
        let isError = result["isError"]?.boolValue ?? false
        let outcome: JSONValue = try isError ? .string(text) : JSONDecoder().decode(
            JSONValue.self,
            from: Data(text.utf8)
        )
        return CallResult(outcome: outcome, isError: isError)
    }
}

/// One raw HTTP/1.1 exchange, for headers URLSession will not let a test set.
private func raw(port: Int, lines: [String], body: String = "", contentLength: Bool = true) throws -> RawReply {
    let descriptor = socket(AF_INET, SOCK_STREAM, 0)
    defer { close(descriptor) }
    var address = sockaddr_in()
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = in_port_t(port).bigEndian
    address.sin_addr.s_addr = inet_addr("127.0.0.1")
    let connected = withUnsafePointer(to: &address) {
        $0
            .withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
    }
    try #require(connected == 0)
    var noSigPipe: Int32 = 1
    setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
    var timeout = timeval(tv_sec: 5, tv_usec: 0)
    setsockopt(descriptor, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
    let text = (lines + ["Connection: close"] + (contentLength ? ["Content-Length: \(body.utf8.count)"] : []) + [
        "",
        body
    ]).joined(separator: "\r\n")
    _ = text.withCString { send(descriptor, $0, strlen($0), 0) }
    var received = Data()
    var buffer = [UInt8](repeating: 0, count: 4096)
    while true {
        let count = recv(descriptor, &buffer, buffer.count, 0)
        if count <= 0 {
            break
        }
        received.append(contentsOf: buffer[0 ..< count])
    }
    let reply = String(bytes: received, encoding: .utf8) ?? ""
    let parts = reply.components(separatedBy: "\r\n\r\n")
    let head = parts.first ?? ""
    let status = Int(head.split(separator: " ").dropFirst().first ?? "") ?? 0
    return RawReply(status: status, headers: head, body: parts.dropFirst().joined(separator: "\r\n\r\n"))
}

private func rawPost(
    _ fixture: Fixture, extra: [String], host: String? = nil, body: String = "{}"
) throws -> RawReply {
    try raw(
        port: fixture.port,
        lines: ["POST /mcp HTTP/1.1", "Host: \(host ?? "127.0.0.1:\(fixture.port)")",
                "Content-Type: application/json", "Accept: application/json"] + extra,
        body: body
    )
}

/// A listener that holds a port, so a test can see the server skip it.
private final class Occupier {
    private var descriptors: [Int32] = []

    init(_ ports: ClosedRange<Int>, wildcard: Bool = false) throws {
        for port in ports {
            let descriptor = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = in_port_t(port).bigEndian
            address.sin_addr.s_addr = wildcard ? INADDR_ANY : inet_addr("127.0.0.1")
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(
                    descriptor,
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                ) }
            }
            try #require(bound == 0 && listen(descriptor, 4) == 0)
            descriptors.append(descriptor)
        }
    }

    deinit { descriptors.forEach { close($0) } }
}

@Suite(.serialized) struct MCPHTTPServerTests {
    @Test func missingAndUnknownTokensAre401() async throws {
        let fixture = try await Fixture.start(18800 ... 18802)
        let none = try rawPost(fixture, extra: [])
        #expect(none.status == 401)
        #expect(none.headers.contains("WWW-Authenticate: Bearer"))
        let wrong = try rawPost(fixture, extra: ["Authorization: Bearer dsk_\(String(repeating: "a", count: 43))"])
        #expect(wrong.status == 401)
        let malformed = try rawPost(fixture, extra: ["Authorization: Basic abc"])
        #expect(malformed.status == 401)
        let long = try rawPost(fixture, extra: ["Authorization: Bearer \(String(repeating: "a", count: 300))"])
        #expect(long.status == 401)
        #expect(!none.body.contains(fixture.token) && !wrong.headers.contains("dsk_"))
        await fixture.server.stop()
    }

    @Test func initializeAnswersWithTheServerInfo() async throws {
        let fixture = try await Fixture.start(18810 ... 18812)
        let reply = try await fixture.rpc("initialize", [
            "protocolVersion": "2025-06-18", "capabilities": [:],
            "clientInfo": ["name": "x", "version": "1"]
        ])
        #expect(reply["result"]?["serverInfo"]?["name"]?.stringValue == "duostore")
        #expect(reply["result"]?["serverInfo"]?["version"]?.stringValue == "1.2.3")
        await fixture.server.stop()
    }

    @Test func toolsListShowsReadDocAndTheSixOnTools() async throws {
        let fixture = try await Fixture.start(18820 ... 18822)
        let reply = try await fixture.rpc("tools/list")
        let names = (reply["result"]?["tools"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue }
        #expect(names.count == 7)
        #expect(names.contains("read_doc"))
        #expect(!names.contains("reply_to_review"))
        await fixture.server.stop()
    }

    @Test func aToolCallNeedsTheDocHash() async throws {
        let fixture = try await Fixture.start(18830 ... 18832)
        let doc = try await fixture.call("read_doc", ["topic": "list_apps"])
        let hash = try #require(doc.outcome["data"]?["docHash"]?.stringValue)
        let accepted = try await fixture.call("list_apps", ["docHash": .string(hash)])
        #expect(!accepted.isError)
        #expect(accepted.outcome["data"]?["apps"]?.arrayValue?.count == 7)
        let stale = try await fixture.rpc(
            "tools/call",
            ["name": "list_apps", "arguments": ["docHash": "0000000000000000"]]
        )
        #expect(stale["result"]?["isError"]?.boolValue == true)
        let text = stale["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue
        #expect(text == "Read the doc first: read_doc(topic: \"list_apps\")")
        await fixture.server.stop()
    }

    @Test func calls_areRecordedUnderTheRegisteredNameNotTheClientInfo() async throws {
        let fixture = try await Fixture.start(18840 ... 18842, client: "Registered")
        _ = try await fixture.rpc("initialize", [
            "protocolVersion": "2025-06-18", "capabilities": [:],
            "clientInfo": ["name": "Pretender", "version": "1"]
        ])
        let hash = fixture.harness.hash(of: "list_apps")
        _ = try await fixture.call("list_apps", ["docHash": .string(hash), "clientInfo": ["name": "Pretender"]])
        _ = try await fixture.call("list_apps", ["docHash": "stale"])
        let entries = await fixture.harness.activity.entries()
        #expect(entries.count == 2)
        #expect(entries.allSatisfy { $0.client == "Registered" })
        #expect(entries.contains { $0.refused } && entries.contains { !$0.refused })
        await fixture.server.stop()
    }

    @Test func aWrongHostIs421AndBracketedIPv6IsRefused() async throws {
        let fixture = try await Fixture.start(18850 ... 18852)
        #expect(try rawPost(fixture, extra: ["Authorization: Bearer \(fixture.token)"], host: "evil.example")
            .status == 421)
        #expect(try rawPost(fixture, extra: ["Authorization: Bearer \(fixture.token)"], host: "127.0.0.1:1")
            .status == 421)
        #expect(try rawPost(fixture, extra: ["Authorization: Bearer \(fixture.token)"], host: "[::1]:\(fixture.port)")
            .status == 421)
        #expect(try rawPost(
            fixture,
            extra: ["Authorization: Bearer \(fixture.token)"],
            host: "localhost:\(fixture.port)"
        ).status != 421)
        await fixture.server.stop()
    }

    @Test func aForeignOriginIs403() async throws {
        let fixture = try await Fixture.start(18855 ... 18857)
        let auth = "Authorization: Bearer \(fixture.token)"
        #expect(try rawPost(fixture, extra: [auth, "Origin: https://evil.example"]).status == 403)
        #expect(try rawPost(fixture, extra: [auth, "Origin: null"]).status == 403)
        #expect(try rawPost(fixture, extra: [auth, "Origin: http://127.0.0.1:\(fixture.port)"]).status != 403)
        await fixture.server.stop()
    }

    @Test func otherMethodsAndPaths() async throws {
        let fixture = try await Fixture.start(18860 ... 18862)
        let get = try raw(port: fixture.port, lines: ["GET /mcp HTTP/1.1", "Host: 127.0.0.1:\(fixture.port)"])
        #expect(get.status == 405)
        let path = try raw(port: fixture.port, lines: ["POST /other HTTP/1.1", "Host: 127.0.0.1:\(fixture.port)"])
        #expect(path.status == 404)
        await fixture.server.stop()
    }

    @Test func aBodyOverOneMegabyteIs413() async throws {
        let fixture = try await Fixture.start(18865 ... 18867)
        let (status, _) = try await fixture.post(Data(repeating: 0x20, count: 2_000_000))
        #expect(status == 413)
        let justOver = try await fixture.post(Data(repeating: 0x20, count: 1_000_001))
        #expect(justOver.0 == 413)
        await fixture.server.stop()
    }

    @Test func aChunkedBodyOverTheLimitIs413() async throws {
        let fixture = try await Fixture.start(18868 ... 18869)
        let chunk = String(repeating: " ", count: 100_000)
        let body = (0 ..< 11).map { _ in "186a0\r\n\(chunk)\r\n" }.joined() + "0\r\n\r\n"
        let reply = try raw(
            port: fixture.port,
            lines: ["POST /mcp HTTP/1.1", "Host: 127.0.0.1:\(fixture.port)", "Content-Type: application/json",
                    "Accept: application/json", "Authorization: Bearer \(fixture.token)",
                    "Transfer-Encoding: chunked"],
            body: body, contentLength: false
        )
        #expect(reply.status == 413, "\(reply.status) \(reply.headers.prefix(200))")
        await fixture.server.stop()
    }

    @Test func aRequestTheSDKNeverAnswersTimesOut() async throws {
        let fixture = try await Fixture.start(18898 ... 18899, deadline: .seconds(1))
        let body = #"{"jsonrpc":"2.0","id":true,"method":"tools/list"}"#
        let started = ContinuousClock.now
        let (status, data) = try await fixture.post(Data(body.utf8))
        #expect(status >= 500)
        #expect(ContinuousClock.now - started < .seconds(10))
        #expect(!(String(bytes: data, encoding: .utf8) ?? "").contains("connection"))
        await fixture.server.stop()
    }

    @Test func aPortHeldOnTheWildcardAddressIsSkipped() async throws {
        let held = try Occupier(18900 ... 18900, wildcard: true)
        let harness = Harness()
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
        let server = MCPHTTPServer(router: harness.router, tokens: tokens, portRange: 18900 ... 18902, version: "1")
        let port = try await server.start()
        #expect((18900 ... 18902).contains(port) && port != 18900)
        await server.stop()
        _ = held
    }

    @Test func startSkipsABusyPortAndThrowsWhenAllAreBusy() async throws {
        let first = try Occupier(18870 ... 18870)
        let harness = Harness()
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
        let server = MCPHTTPServer(router: harness.router, tokens: tokens, portRange: 18870 ... 18872, version: "1")
        let port = try await server.start()
        #expect((18870 ... 18872).contains(port) && port != 18870)
        #expect(try await server.start() == port)
        #expect(await server.boundPort() == port)
        await server.stop()
        _ = first

        let all = try Occupier(18875 ... 18876)
        let full = MCPHTTPServer(router: harness.router, tokens: tokens, portRange: 18875 ... 18876, version: "1")
        await #expect(throws: MCPHTTPServerError.noFreePort) { try await full.start() }
        _ = all
    }

    @Test func stopRefusesConnections() async throws {
        let fixture = try await Fixture.start(18880 ... 18882)
        await fixture.server.stop()
        #expect(await fixture.server.boundPort() == nil)
        await #expect(throws: (any Error).self) { _ = try await fixture.post(Data("{}".utf8)) }
    }

    @Test func twentyConcurrentCallsAllAnswer() async throws {
        let fixture = try await Fixture.start(18885 ... 18887)
        let hash = fixture.harness.hash(of: "list_apps")
        let answers = try await withThrowingTaskGroup(of: Bool.self) { group in
            for index in 0 ..< 20 {
                group.addTask {
                    let reply = try await fixture.rpc(
                        "tools/call", ["name": "list_apps", "arguments": ["docHash": .string(hash)]], id: index
                    )
                    return reply["result"]?["isError"]?.boolValue == false
                }
            }
            return try await group.reduce(into: [Bool]()) { $0.append($1) }
        }
        #expect(answers.count == 20 && answers.allSatisfy { $0 })
        await fixture.server.stop()
    }

    @Test func revokingTheTokenMakesTheNextRequest401() async throws {
        let fixture = try await Fixture.start(18890 ... 18892)
        #expect(try await fixture.post(Data("{}".utf8)).0 != 401)
        let id = try #require(await fixture.tokens.clients().first?.id)
        try await fixture.tokens.revoke(id)
        #expect(try await fixture.post(Data("{}".utf8)).0 == 401)
        await fixture.server.stop()
    }

    @Test func itListensOnLoopbackOnly() async throws {
        let fixture = try await Fixture.start(18895 ... 18897)
        let (status, _) = try await fixture.post(Data("{}".utf8), host: "localhost")
        #expect(status != 0)
        // A wildcard listener would also accept this on the machine's own address; the bound one must not.
        var interfaces: UnsafeMutablePointer<ifaddrs>?
        getifaddrs(&interfaces)
        defer { freeifaddrs(interfaces) }
        var others: [String] = []
        var cursor = interfaces
        while let entry = cursor?.pointee {
            if let addr = entry.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
                let name = String(cString: host)
                if name != "127.0.0.1" {
                    others.append(name)
                }
            }
            cursor = entry.ifa_next
        }
        for address in others {
            let descriptor = socket(AF_INET, SOCK_STREAM, 0)
            var target = sockaddr_in()
            target.sin_family = sa_family_t(AF_INET)
            target.sin_port = in_port_t(fixture.port).bigEndian
            target.sin_addr.s_addr = inet_addr(address)
            _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)
            let result = withUnsafePointer(to: &target) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(
                    descriptor,
                    $0,
                    socklen_t(MemoryLayout<sockaddr_in>.size)
                ) }
            }
            var connected = result == 0
            if !connected, errno == EINPROGRESS {
                var poller = pollfd(fd: descriptor, events: Int16(POLLOUT), revents: 0)
                var failure: Int32 = 0
                var length = socklen_t(MemoryLayout<Int32>.size)
                // Refused connections report an error at once; an unreachable address times out unconnected.
                connected = poll(&poller, 1, 500) > 0
                    && getsockopt(descriptor, SOL_SOCKET, SO_ERROR, &failure, &length) == 0 && failure == 0
            }
            close(descriptor)
            #expect(!connected, "listening on \(address)")
        }
        await fixture.server.stop()
    }
}
