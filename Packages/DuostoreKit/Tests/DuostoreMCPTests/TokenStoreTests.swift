import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

func makeTempDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("duostore-test-\(UUID().uuidString)")
}

struct TokenStoreTests {
    private func make() -> (TokenStore, InMemoryMCPStateStore) {
        let state = InMemoryMCPStateStore()
        return (TokenStore(store: state, now: { fixedNow }), state)
    }

    @Test func aTokenHasTheRightShapeAndTwoDiffer() async throws {
        let (tokens, _) = make()
        let first = try await tokens.create(named: "A")
        let second = try await tokens.create(named: "B")
        #expect(first.hasPrefix("dsk_"))
        #expect(first.dropFirst(4).count >= 43)
        #expect(first != second)
        #expect(first.dropFirst(4).allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }

    @Test func clientForFindsTheTokenAndSetsLastUsed() async throws {
        let (tokens, _) = make()
        let token = try await tokens.create(named: "Claude Code")
        #expect(await tokens.clients().first?.lastUsed == nil)
        let client = try #require(await tokens.client(for: token))
        #expect(client.name == "Claude Code")
        #expect(client.lastUsed == fixedNow)
        #expect(await tokens.clients().first?.lastUsed == fixedNow)
    }

    @Test func wrongTokensAreRejected() async throws {
        let (tokens, _) = make()
        let token = try await tokens.create(named: "A")
        var changed = token
        let last = changed.removeLast()
        changed.append(last == "A" ? "B" : "A")
        #expect(await tokens.client(for: "dsk_nope") == nil)
        #expect(await tokens.client(for: changed) == nil)
        #expect(await tokens.client(for: "") == nil)
        #expect(await tokens.client(for: String(token.dropFirst(4))) == nil)
    }

    @Test func tokensOfTheWrongShapeAreTurnedAwayBeforeHashing() async throws {
        let (tokens, _) = make()
        let token = try await tokens.create(named: "A")
        #expect(token.utf8.count == 47)
        let body = String(token.dropFirst(4))
        let huge = String(repeating: "a", count: 1_000_000)
        var samples: [String] = ["", "xxx_" + body, "dsk_", huge]
        samples.append("dsk_" + huge)
        samples.append(String(token.dropLast()) + "\u{0}")
        samples.append(String(token.dropLast(2)) + "\u{e9}")
        samples.append(String(token.dropLast(2)) + "\u{e9}\u{e9}")
        for sample in samples {
            #expect(await tokens.client(for: sample) == nil)
        }
        #expect(!TokenHasher.hasTokenShape(String(token.dropLast()) + "\u{e9}"))
        #expect(TokenHasher.hasTokenShape(token))
    }

    @Test func revokeRemovesTheClient() async throws {
        let (tokens, _) = make()
        let token = try await tokens.create(named: "A")
        let id = try #require(await tokens.client(for: token)).id
        try await tokens.revoke(id)
        #expect(await tokens.client(for: token) == nil)
        #expect(await tokens.clients().isEmpty)
        try await tokens.revoke("unknown")
    }

    @Test func namesAreCleanedAndDuplicatesNumbered() async throws {
        let (tokens, _) = make()
        _ = try await tokens.create(named: "  Cursor  ")
        _ = try await tokens.create(named: "cursor")
        _ = try await tokens.create(named: "Cursor")
        #expect(await tokens.clients().map(\.name) == ["Cursor", "cursor 2", "Cursor 3"])
        await #expect(throws: MCPError.invalidName) { try await tokens.create(named: "") }
        await #expect(throws: MCPError.invalidName) { try await tokens.create(named: " \t\n ") }
    }

    @Test func invisibleAndControlCharactersAreRemoved() async throws {
        let (tokens, _) = make()
        _ = try await tokens.create(named: "Evil\u{202E}Name\u{200B}\u{2028}Two\nLines")
        #expect(await tokens.clients().map(\.name) == ["EvilName Two Lines"])
        await #expect(throws: MCPError.invalidName) { try await tokens.create(named: "\u{202E}\u{200B}\u{2028}\n") }
    }

    @Test func longNamesAreCappedByCharactersAndBytes() async throws {
        let (tokens, _) = make()
        let emoji = String(repeating: "e\u{301}\u{1F600}\u{FE0F}", count: 100)
        _ = try await tokens.create(named: emoji)
        let name = try #require(await tokens.clients().first?.name)
        #expect(name.count <= 40)
        #expect(name.utf8.count <= 120)
        #expect(!name.isEmpty)
        let long = String(repeating: "x", count: 100)
        _ = try await tokens.create(named: long)
        _ = try await tokens.create(named: long)
        let names = await tokens.clients().map(\.name)
        #expect(names[1].count == 40)
        #expect(names[2].count <= 40)
        #expect(names[2].hasSuffix(" 2"))
        #expect(Set(names).count == 3)
    }

    @Test func theCleanerIsSharedWithTheActivityLog() async {
        let log = ActivityLog(now: { fixedNow })
        await log.record(tool: "list_apps", client: "A\u{202E}B\u{200B}\n", summary: "", wrote: false, refused: false)
        #expect(await log.entries().first?.client == "AB")
        #expect(ClientName.clean("   ") == nil)
        #expect(ClientName.clean(nil) == nil)
    }

    @Test func toolSwitchesFollowTheCatalogueAndPersist() async throws {
        let (tokens, state) = make()
        #expect(await tokens.isOn("read_doc"))
        #expect(await tokens.isOn("list_apps"))
        #expect(await tokens.isOn("reply_to_review") == false)
        #expect(await tokens.isOn("nonsense") == false)
        try await tokens.setOn("reply_to_review", true)
        try await tokens.setOn("read_doc", false)
        try await tokens.setOn("nonsense", true)
        #expect(await tokens.isOn("reply_to_review"))
        #expect(await tokens.isOn("read_doc"))
        let saved = try await state.load()
        #expect(saved.toolSwitches["nonsense"] == nil)
        #expect(saved.toolSwitches["reply_to_review"] == true)
    }

    @Test func theCleanerStopsReadingAfter4096Scalars() {
        #expect(ClientName.clean(String(repeating: "\u{200B}", count: 5000) + "name") == nil)
        #expect(ClientName.clean(String(repeating: "a", count: 1_000_000))?.count == 40)
    }

    @Test func aNumberedNameIsTrimmed() {
        let base = String(repeating: "a", count: 37) + " bc"
        #expect(base.count == 40)
        let unique = ClientName.unique(base, among: [base])
        #expect(unique == String(repeating: "a", count: 37) + " 2")
        #expect(!unique.hasPrefix(" "))
    }

    @Test func constantTimeComparisonIsCorrect() {
        #expect(TokenHasher.constantTimeEqual([1, 2, 3], [1, 2, 3]))
        #expect(!TokenHasher.constantTimeEqual([1, 2, 3], [1, 2, 4]))
        #expect(!TokenHasher.constantTimeEqual([1, 2, 3], [1, 2]))
        #expect(!TokenHasher.constantTimeEqual([], [0]))
        #expect(TokenHasher.constantTimeEqual([], []))
        #expect(!TokenHasher.constantTimeEqual([0], [UInt8](repeating: 0, count: 257)))
        #expect(!TokenHasher.constantTimeEqual([UInt8](repeating: 7, count: 256), []))
    }

    @Test func noTokenOrHashAppearsInAnyDescription() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = FileMCPStateStore(directory: directory)
        let memory = InMemoryMCPStateStore()
        let tokens = TokenStore(store: file, now: { fixedNow })
        let memoryTokens = TokenStore(store: memory, now: { fixedNow })
        let token = try await tokens.create(named: "Probe")
        let memoryToken = try await memoryTokens.create(named: "Probe")
        let state = try await file.load()
        let stored = try #require(state.clients.first)
        let activity = ActivityLog(now: { fixedNow })
        let repository = LiveMCPRepository(
            tokens: tokens, state: file, activity: activity, server: RecordingServer()
        )
        let secrets = [token, memoryToken, stored.tokenHash, TokenHasher.hash(memoryToken)]
        let subjects: [Any] = [
            stored, state, tokens, memoryTokens, memory, file, repository, activity,
            MCPError.invalidName, MCPStateIssue.corrupt, MCPStateIssue.unreadable
        ]
        for subject in subjects {
            var texts = [String(describing: subject), String(reflecting: subject)]
            var dumped = ""
            dump(subject, to: &dumped)
            texts.append(dumped)
            texts.append(contentsOf: mirrorText(subject, depth: 0))
            for text in texts {
                for secret in secrets {
                    #expect(!text.contains(secret))
                    #expect(!text.contains(String(secret.dropFirst(4).prefix(16))))
                }
            }
        }
    }
}

private func mirrorText(_ value: Any, depth: Int) -> [String] {
    guard depth < 6 else { return [] }
    var out: [String] = []
    for child in Mirror(reflecting: value).children {
        out.append(String(describing: child.value))
        out.append(contentsOf: mirrorText(child.value, depth: depth + 1))
    }
    return out
}

actor RecordingServer: MCPServerControl {
    var port: Int?
    var startError: (any Error)?
    var startCount = 0
    var stopCount = 0
    var nextPort = 8765

    func fail(with error: (any Error)?) {
        startError = error
    }

    func use(port: Int) {
        nextPort = port
    }

    func start() async throws -> Int {
        startCount += 1
        if let startError {
            throw startError
        }
        port = nextPort
        return nextPort
    }

    func stop() async {
        stopCount += 1
        port = nil
    }

    func boundPort() async -> Int? {
        port
    }
}
