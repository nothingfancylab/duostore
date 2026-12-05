@testable import DuostoreMCP
import Foundation
import Testing

struct SignInStateTests {
    private static let hashA = String(repeating: "ab", count: 32)
    private static let hashB = String(repeating: "cd", count: 32)
    private static let hashC = String(repeating: "ef", count: 32)

    private static func signIn(id: String, redirect: String, hash: String) -> String {
        #"{"id":"\#(id)","name":"N","redirectURIs":["\#(redirect)"],"created":"2026-12-01T10:00:00Z","#
            + #""refreshHash":"\#(hash)"}"#
    }

    private func decode(_ text: String) throws -> MCPState {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(MCPState.self, from: Data(text.utf8))
    }

    @Test func aStateWithSignInsRoundTripsThroughTheFile() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        var state = MCPState.defaults
        state.signIns = [StoredSignIn(
            id: "client-1", name: "Claude Code", redirectURIs: ["http://localhost:4567/callback"], created: fixedNow,
            lastUsed: fixedNow, refreshHash: Self.hashA, accessHash: Self.hashB,
            accessExpiry: fixedNow.addingTimeInterval(3600)
        )]
        let saved = state
        try await FileMCPStateStore(directory: directory).update { $0 = saved }
        #expect(try await FileMCPStateStore(directory: directory).load() == saved)
    }

    @Test func aFileFromBeforeSignInsLoadsWithNone() throws {
        let state = try decode(#"""
        {"version":2,"isServerOn":true,"port":8766,"toolSwitches":{},"clients":[
         {"id":"c1","name":"Desk","tokenHash":"\#(Self.hashA)","created":"2026-12-01T10:00:00Z"}]}
        """#)
        #expect(state.clients.map(\.name) == ["Desk"])
        #expect(state.signIns.isEmpty)
        #expect(state.droppedClientCount == 0)
    }

    @Test func invalidSignInsAreDroppedAndDuplicatesMakeTheFileCorrupt() throws {
        let good = Self.signIn(id: "s1", redirect: "http://localhost/cb", hash: Self.hashB)
        let badHash = Self.signIn(id: "s2", redirect: "http://localhost/cb", hash: "xyz")
        let remote = Self.signIn(id: "s3", redirect: "https://evil.example/cb", hash: Self.hashC)
        let state = try decode(#"{"version":2,"signIns":[\#(good),\#(badHash),\#(remote)]}"#)
        #expect(state.signIns.map(\.id) == ["s1"])
        #expect(state.droppedClientCount == 2)

        let client = #"{"id":"s1","name":"Desk","tokenHash":"\#(Self.hashA)","created":"2026-12-01T10:00:00Z"}"#
        #expect(throws: (any Error).self) { try decode(#"{"clients":[\#(client)],"signIns":[\#(good)]}"#) }
        let sameHash = #"{"id":"c9","name":"Desk","tokenHash":"\#(Self.hashB)","created":"2026-12-01T10:00:00Z"}"#
        #expect(throws: (any Error).self) { try decode(#"{"clients":[\#(sameHash)],"signIns":[\#(good)]}"#) }
    }

    @Test func theFileHoldsHashesAndNeverAnIssuedToken() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let tokens = TokenStore(store: FileMCPStateStore(directory: directory), now: { fixedNow })
        let first = try await tokens.signIn(clientID: "client-1", name: "Claude Code", redirectURIs: [
            "http://localhost:4567/callback"
        ])
        guard case let .issued(second) = try await tokens.refresh(clientID: "client-1", refreshToken: first.refresh)
        else {
            Issue.record("refresh refused")
            return
        }
        let text = try String(contentsOf: directory.appendingPathComponent(FileMCPStateStore.fileName), encoding: .utf8)
        for token in [first.access, first.refresh, second.access, second.refresh] {
            #expect(!text.contains(token))
            #expect(!text.contains(String(token.dropFirst(4))))
        }
        #expect(text.contains(TokenHasher.hash(second.refresh)))
    }

    @Test func issuedTokensAndTheBrokerHideTheirSecrets() {
        let issued = IssuedTokens(
            access: TokenHasher.makeToken(prefix: TokenHasher.accessPrefix),
            refresh: TokenHasher.makeToken(prefix: TokenHasher.refreshPrefix), expiresIn: 3600
        )
        let texts = [String(describing: issued), String(reflecting: issued),
                     "\(Mirror(reflecting: issued).children.map(\.value))"]
        for text in texts {
            #expect(!text.contains(issued.access) && !text.contains(issued.refresh))
        }
        let broker = SignInBroker(tokens: TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow }), now: {
            fixedNow
        })
        #expect(Mirror(reflecting: broker).children.isEmpty)
    }

    @Test func descriptionsNeverShowAHash() {
        let signIn = StoredSignIn(
            id: "s1", name: "Claude Code", redirectURIs: ["http://localhost/cb"], created: fixedNow,
            refreshHash: Self.hashA, accessHash: Self.hashB, accessExpiry: fixedNow
        )
        var state = MCPState.defaults
        state.signIns = [signIn]
        let texts = [String(describing: signIn), String(reflecting: signIn), String(describing: state),
                     String(reflecting: state), "\(Mirror(reflecting: signIn).children.map(\.value))"]
        for text in texts {
            #expect(!text.contains(Self.hashA) && !text.contains(Self.hashB))
        }
    }

    @Test func loopbackRedirectsParseMatchAndEncode() throws {
        let registered = try #require(LoopbackRedirect("http://localhost:4567/callback"))
        #expect(LoopbackRedirect("http://localhost:1/callback").map(registered.matches) == true)
        #expect(LoopbackRedirect("http://localhost:4567/callback/").map(registered.matches) == false)
        #expect(LoopbackRedirect("http://127.0.0.1:4567/callback").map(registered.matches) == false)
        #expect(LoopbackRedirect("HTTP://LOCALHOST/callback")?.host == "localhost")
        #expect(LoopbackRedirect("http://[::1]:8/cb")?.host == "::1")
        let refusals = ["https://localhost/cb", "http://localhost.evil.example/cb", "http://a:b@127.0.0.1/cb",
                        "http://127.0.0.1/cb#frag", "//localhost/cb", String(repeating: "a", count: 600)]
        for refused in refusals {
            #expect(LoopbackRedirect(refused) == nil, "\(refused)")
        }
        let withQuery = try #require(LoopbackRedirect("http://[::1]:8/cb?x=1"))
        #expect(withQuery.url(adding: [("state", "a+b &c")]) == "http://[::1]:8/cb?x=1&state=a%2Bb%20%26c")
    }

    @Test func aVerifierMatchesOnlyItsOwnChallenge() {
        let verifier = SignInFixture.makeVerifier("pkce")
        let challenge = SignInFixture.challenge(verifier)
        #expect(SignInBroker.isChallenge(challenge))
        #expect(SignInBroker.verifierMatches(verifier, challenge: challenge))
        #expect(!SignInBroker.verifierMatches(SignInFixture.makeVerifier("other"), challenge: challenge))
        #expect(!SignInBroker.verifierMatches("short", challenge: SignInFixture.challenge("short")))
    }
}
