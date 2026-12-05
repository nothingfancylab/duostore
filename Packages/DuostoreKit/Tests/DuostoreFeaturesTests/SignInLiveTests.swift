import DuostoreCore
@testable import DuostoreFeatures
@testable import DuostoreMCP
import Foundation
import Testing

private let signInNow = Date(timeIntervalSince1970: 1_796_119_200)

/// The state in memory only.
private actor SignInMemoryState: MCPStateStore {
    private var state = MCPState.defaults

    func load() async throws -> MCPState {
        state
    }

    func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value {
        var copy = state
        let step = try body(&copy)
        state = copy
        return step.value
    }
}

/// Listens on nothing.
private actor NoServer: MCPServerControl {
    func start() async throws -> Int {
        8768
    }

    func stop() async {}

    func boundPort() async -> Int? {
        nil
    }
}

/// The path the app uses: the broker's stream into `AppModel`, the answer back through the live repository.
@MainActor
struct SignInLiveTests {
    private static let redirect = "http://localhost:1/cb"

    @Test func theAppSeesEachRequestAndAnswersItThroughTheRepository() async throws {
        let state = SignInMemoryState()
        let tokens = TokenStore(store: state, now: { signInNow })
        let broker = SignInBroker(tokens: tokens, now: { signInNow }, approvalTimeout: .seconds(2))
        let live = LiveMCPRepository(
            tokens: tokens, state: state, activity: ActivityLog(now: { signInNow }), server: NoServer(), signIns: broker
        )
        let app = AppModel(scenario: .sample, clock: { signInNow })
        app.useServerRepository(live)
        // The stream keeps only the newest value, so the timeout leaves room to read each request first.
        var updates = broker.requests.makeAsyncIterator()
        let registration = await broker.register(name: "Claude Code", redirectURIs: [Self.redirect])
        let parameters = AuthorizeParameters(
            clientID: registration.clientID, redirectURI: Self.redirect,
            challenge: String(repeating: "a", count: 43), state: "s", issuer: "http://127.0.0.1:1"
        )

        // Allowed in the app.
        let first = try await broker.begin(parameters)
        try app.presentSignIn(#require(await updates.next()))
        #expect(app.signInRequest?.id == first)
        #expect(app.route == .mcp)
        await app.decideSignIn(first, allow: true)
        #expect(await updates.next() == .some(nil))
        guard case let .done(location) = await broker.wait(first) else {
            Issue.record("not decided")
            return
        }
        #expect(location.contains("code="))

        // Not answered in time: the stream says so, and the app clears it.
        let second = try await broker.begin(parameters)
        try app.presentSignIn(#require(await updates.next()))
        #expect(app.signInRequest?.id == second)
        let ended = try #require(await updates.next())
        #expect(ended == nil)
        app.presentSignIn(ended)
        #expect(app.signInRequest == nil)
        #expect(await broker.wait(second) != .pending)

        // The server stops while one waits.
        let third = try await broker.begin(parameters)
        _ = await updates.next()
        await broker.cancelPending()
        #expect(await updates.next() == .some(nil))
        guard case let .done(denied) = await broker.wait(third) else {
            Issue.record("not ended")
            return
        }
        #expect(denied.contains("error=access_denied"))
    }
}
