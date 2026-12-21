import Darwin
import Foundation
import HTTPTypes
import Hummingbird
import Logging
import MCP
import Synchronization

/// Why `start()` failed.
public enum MCPHTTPServerError: Error, Equatable {
    /// Every port in the range is taken.
    case noFreePort
}

/// Serves the tool router over HTTP on `127.0.0.1` at `POST /mcp`, and the endpoints a client signs in
/// with (`MCPHTTPServer+OAuth.swift`).
public actor MCPHTTPServer: MCPServerControl {
    private struct Running {
        let port: Int
        let task: Task<Void, Never>
    }

    /// Replaced when the app's data changes; each request reads the current one.
    private let router: Mutex<ToolRouter>
    let tokens: TokenStore
    let broker: SignInBroker
    /// How long one `/authorize/wait` request is held before the browser is asked to wait again.
    let holdDuration: Duration
    private let portRange: ClosedRange<Int>
    private let serverName: String
    private let version: String
    /// When a request that was never answered is given up.
    let requestDeadline: Duration
    private var running: Running?
    /// Tried first: clients are set up with one address.
    private var preferredPort: Int?
    private var starting: Task<Int, any Error>?

    /// `broker` holds sign-ins; without one the server makes its own on the system clock.
    public init(
        router: ToolRouter,
        tokens: TokenStore,
        broker: SignInBroker? = nil,
        portRange: ClosedRange<Int> = 8765 ... 8775,
        serverName: String = "duostore",
        version: String
    ) {
        self.init(
            router: router, tokens: tokens, broker: broker, portRange: portRange, serverName: serverName,
            version: version, requestDeadline: ToolRouter.syncWait + .seconds(10)
        )
    }

    init(
        router: ToolRouter,
        tokens: TokenStore,
        broker: SignInBroker? = nil,
        portRange: ClosedRange<Int>,
        serverName: String,
        version: String,
        requestDeadline: Duration,
        holdDuration: Duration = .seconds(25)
    ) {
        self.requestDeadline = requestDeadline
        self.holdDuration = holdDuration
        self.router = Mutex(router)
        self.tokens = tokens
        self.broker = broker ?? SignInBroker(tokens: tokens, now: { Date() })
        self.portRange = portRange
        self.serverName = serverName
        self.version = version
    }

    public func boundPort() -> Int? {
        running?.port
    }

    /// The port `start()` tries first. Ignored when outside the range.
    public func prefer(port: Int?) async {
        preferredPort = port
    }

    /// Answers later requests from `router`; the listening port does not change.
    public nonisolated func replaceRouter(_ new: ToolRouter) {
        router.withLock { $0 = new }
    }

    /// Binds the first free port in the range and returns it. Does nothing if already listening.
    /// Throws `MCPHTTPServerError.noFreePort` when the whole range is taken.
    public func start() async throws -> Int {
        if let running {
            return running.port
        }
        if let starting {
            return try await starting.value
        }
        let attempt = Task { try await bindFirstFreePort() }
        starting = attempt
        defer { starting = nil }
        return try await attempt.value
    }

    /// Stops listening and gives requests in flight up to two seconds to finish. A sign-in waiting for the
    /// person is denied.
    public func stop() async {
        guard let current = running else { return }
        running = nil
        await broker.cancelPending()
        current.task.cancel()
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await current.task.value }
            group.addTask { try? await Task.sleep(for: .seconds(2)) }
            await group.next()
            group.cancelAll()
        }
    }

    private func bindFirstFreePort() async throws -> Int {
        // The saved port first: clients are set up with one address.
        if let preferred = preferredPort, portRange.contains(preferred), await bind(preferred) {
            return preferred
        }
        for port in portRange where port != preferredPort {
            if await bind(port) {
                return port
            }
        }
        throw MCPHTTPServerError.noFreePort
    }

    /// True when something already accepts connections on `port` of the loopback address.
    /// Address reuse is on (so a port with closing connections comes back at once), which means the
    /// system no longer refuses a port another process listens on; this asks instead.
    private nonisolated func isHeldByAnother(_ port: Int) -> Bool {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var timeout = timeval(tv_sec: 0, tv_usec: 200_000)
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = in_port_t(port).bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(descriptor, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        return result == 0
    }

    /// Listens on `port` and records it; false when the port is taken.
    private func bind(_ port: Int) async -> Bool {
        guard !isHeldByAnother(port) else { return false }
        let (events, continuation) = AsyncStream<Bool>.makeStream()
        let app = Application(
            responder: CallbackResponder<BasicRequestContext> { [self] request, _ in
                await handle(request, port: port)
            },
            server: .http1(configuration: .init(idleTimeout: .seconds(30))),
            configuration: .init(address: .hostname("127.0.0.1", port: port), reuseAddress: true),
            onServerRunning: { _ in continuation.yield(true) },
            logger: Logger(label: "duostore.mcp", factory: { _ in SwiftLogNoOpLogHandler() })
        )
        let task = Task {
            try? await app.runService(gracefulShutdownSignals: [])
            continuation.yield(false)
        }
        for await listening in events {
            if listening {
                running = Running(port: port, task: task)
                preferredPort = port
                return true
            }
            break
        }
        await task.value
        return false
    }

    // MARK: Request handling

    private nonisolated func handle(_ request: Request, port: Int) async -> Response {
        guard request.uri.path == "/mcp" else { return await handleSignIn(request, port: port) }
        guard request.method == .post else {
            return RequestAdapter.plain(405, [.allow: "POST"])
        }
        // Rejected before any work: no token lookup, no body.
        guard let token = RequestAdapter.bearerToken(in: request.headers) else {
            return unauthorized(request, port: port)
        }
        guard RequestAdapter.isAllowedHost(request.head.authority, port: port) else {
            return RequestAdapter.plain(421)
        }
        guard RequestAdapter.isAllowedOrigin(request.headers[.origin], port: port) else {
            return RequestAdapter.plain(403)
        }
        guard let client = await tokens.client(for: token) else { return unauthorized(request, port: port) }
        let declared = request.headers[.contentLength].flatMap { Int($0) } ?? 0
        guard declared <= RequestAdapter.maxBodyBytes else { return RequestAdapter.plain(413) }
        var request = request
        let body: ByteBuffer
        do {
            body = try await request.collectBody(upTo: RequestAdapter.maxBodyBytes)
        } catch let error as any HTTPResponseError where error.status == .contentTooLarge {
            return RequestAdapter.plain(413)
        } catch {
            return RequestAdapter.plain(400)
        }
        let sdkRequest = RequestAdapter.sdkRequest(from: request, body: Data(buffer: body))
        let bridge = SDKBridge(
            router: router.withLock { $0 },
            serverName: serverName,
            version: version,
            deadline: requestDeadline
        )
        let answer = await bridge.answer(sdkRequest, client: client.name)
        return RequestAdapter.response(from: answer)
    }

    /// Points the client at the metadata it signs in with. The address uses the request's `Host` only when
    /// it is one the server accepts; otherwise `127.0.0.1`.
    private nonisolated func unauthorized(_ request: Request, port: Int) -> Response {
        let origin = OAuthAddresses.origin(request.head.authority, port: port)
        let metadata = origin + OAuthAddresses.resourceMetadataPath
        return RequestAdapter.plain(401, [.wwwAuthenticate: "Bearer resource_metadata=\"\(metadata)\""])
    }
}
