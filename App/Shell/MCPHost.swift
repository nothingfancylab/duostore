import DuostoreCore
import DuostoreMCP
import Foundation

/// Owns the MCP server for the life of the app: one state file shared by the tokens and the repository,
/// the activity log, the tool router and the loopback listener. The server is off until the saved state
/// says on or the person turns it on.
///
/// Only one running copy may own the state file. A copy that cannot take `StateLock` starts no server and
/// shows the MCP screen read-only with a notice (`ownsState` is false).
@MainActor
final class MCPHost {
    let repository: any MCPRepository
    /// False when another running copy holds the state directory.
    let ownsState: Bool

    private let live: LiveMCPRepository
    /// Held for the life of the process.
    private let lock: StateLock?

    private let state: FileMCPStateStore
    private let tokens: TokenStore
    private let activity: ActivityLog
    private let server: MCPHTTPServer
    private let signIns: SignInBroker
    private let clock: @Sendable () -> Date

    /// The state file lives in `directory`, created when first written.
    init(directory: URL, repositories: Repositories, isSampleData: Bool, clock: @escaping @Sendable () -> Date) {
        self.clock = clock
        lock = StateLock(directory: directory)
        ownsState = lock != nil
        let state = FileMCPStateStore(directory: directory, now: clock)
        let tokens = TokenStore(store: state, now: clock)
        let activity = ActivityLog(now: clock)
        let router = Self.router(
            repositories,
            isSampleData: isSampleData,
            tokens: tokens,
            activity: activity,
            clock: clock
        )
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let signIns = SignInBroker(tokens: tokens, now: clock)
        let server = MCPHTTPServer(router: router, tokens: tokens, broker: signIns, version: version)
        self.state = state
        self.tokens = tokens
        self.activity = activity
        self.server = server
        self.signIns = signIns
        let live = LiveMCPRepository(
            tokens: tokens, state: state, activity: activity, server: server, signIns: signIns
        )
        self.live = live
        repository = lock == nil ? ManagedElsewhereRepository() : live
    }

    /// The default state directory: Application Support/Duostore (inside the container when sandboxed).
    static func defaultDirectory() -> URL {
        let base = (try? FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )) ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Duostore", isDirectory: true)
    }

    /// Points the tools at the app's current data. The listening port stays.
    func use(_ repositories: Repositories, isSampleData: Bool) {
        server.replaceRouter(Self.router(
            repositories,
            isSampleData: isSampleData,
            tokens: tokens,
            activity: activity,
            clock: clock
        ))
    }

    /// A client's sign-in waiting for the person whenever it changes; nil once it ended. Read by the app only.
    var signInRequests: AsyncStream<MCPSignInRequest?> {
        signIns.requests
    }

    /// Starts the server when the saved state says on. The saved port is tried first, so the address clients
    /// know stays the same. A failed start leaves the saved "on" alone and shows as a notice on the MCP screen.
    func startIfSaved() async {
        guard ownsState else { return }
        await live.startAtLaunch()
    }

    private static func router(
        _ repositories: Repositories,
        isSampleData: Bool,
        tokens: TokenStore,
        activity: ActivityLog,
        clock: @escaping @Sendable () -> Date
    ) -> ToolRouter {
        // Anything not known to be sample data is reported as live.
        ToolRouter(
            repositories: repositories, docs: DocRegistry(), settings: tokens, activity: activity,
            isSampleData: isSampleData, now: clock
        )
    }
}
