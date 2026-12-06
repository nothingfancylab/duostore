import Darwin
@testable import DuostoreMCP
import Foundation
import Testing

struct CallResult {
    let outcome: JSONValue
    let isError: Bool
}

struct RawReply {
    let status: Int
    let headers: String
    let body: String
}

/// A loopback server on its own port range per test, so the tests never share a port.
struct Fixture {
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

/// One raw HTTP/1.1 exchange, for headers URLSession will not let a test set. The socket blocks, so it runs on
/// a dispatch queue: a test waiting in `recv` on a concurrency thread would keep the server from answering on
/// a machine with few cores.
func raw(port: Int, lines: [String], body: String = "", contentLength: Bool = true) async throws -> RawReply {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(with: Result {
                try rawBlocking(port: port, lines: lines, body: body, contentLength: contentLength)
            })
        }
    }
}

private func rawBlocking(port: Int, lines: [String], body: String, contentLength: Bool) throws -> RawReply {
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

func rawPost(
    _ fixture: Fixture, extra: [String], host: String? = nil, body: String = "{}"
) async throws -> RawReply {
    try await raw(
        port: fixture.port,
        lines: ["POST /mcp HTTP/1.1", "Host: \(host ?? "127.0.0.1:\(fixture.port)")",
                "Content-Type: application/json", "Accept: application/json"] + extra,
        body: body
    )
}
