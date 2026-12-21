import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Synchronization
import Testing

struct FileMCPStateStoreTests {
    private func permissions(_ url: URL) throws -> Int {
        try #require(FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int)
    }

    @Test func aMissingFileGivesTheDefaults() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = try await FileMCPStateStore(directory: directory).load()
        #expect(state == .defaults)
        #expect(!state.isServerOn)
        #expect(state.clients.isEmpty)
        #expect(state.toolSwitches.count == 10)
        #expect(state.toolSwitches["request_analytics_reports"] == false)
        #expect(state.toolSwitches["reply_to_review"] == false)
        #expect(state.toolSwitches["list_apps"] == true)
        #expect(state.toolSwitches["read_doc"] == nil)
    }

    @Test func aStateRoundTripsWithRestrictedPermissions() async throws {
        let directory = makeTempDirectory().appendingPathComponent("nested")
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        let store = FileMCPStateStore(directory: directory)
        var state = MCPState.defaults
        state.isServerOn = true
        state.port = 8766
        state.toolSwitches["reply_to_review"] = true
        state.clients = [StoredClient(
            id: "c1", name: "Claude", tokenHash: String(repeating: "ab", count: 32), created: fixedNow,
            lastUsed: fixedNow
        )]
        let saved = state
        try await store.update { $0 = saved }
        #expect(try await FileMCPStateStore(directory: directory).load() == saved)
        let file = directory.appendingPathComponent("mcp-state.json")
        #expect(try permissions(file) == 0o600)
        #expect(try permissions(directory) == 0o700)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(leftovers == ["mcp-state.json"])
    }

    @Test func theFileHoldsTheHashAndNeverTheToken() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let tokens = TokenStore(store: FileMCPStateStore(directory: directory), now: { fixedNow })
        let token = try await tokens.create(named: "Claude Code")
        let bytes = try Data(contentsOf: directory.appendingPathComponent("mcp-state.json"))
        #expect(bytes.range(of: Data(token.utf8)) == nil)
        #expect(bytes.range(of: Data(token.dropFirst(4).utf8)) == nil)
        #expect(bytes.range(of: Data(TokenHasher.hash(token).utf8)) != nil)
        // A second token store over the same file still recognises the token.
        let again = TokenStore(store: FileMCPStateStore(directory: directory), now: { fixedNow })
        #expect(await again.client(for: token)?.name == "Claude Code")
    }

    @Test func aCorruptFileIsSetAsideAndNothingIsGranted() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("mcp-state.json")
        let garbage = Data("{ not json \u{0}".utf8)
        try garbage.write(to: file)
        let store = FileMCPStateStore(directory: directory)
        #expect(await store.loadIssue() == nil)
        let state = try await store.load()
        #expect(state == .defaults)
        #expect(await store.loadIssue()?.kind == .corrupt)
        #expect(await store.loadIssue()?.message.isEmpty == false)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: directory.appendingPathComponent("mcp-state.corrupt.json")) == garbage)
        // The token store sees no clients, and a later save works.
        let tokens = TokenStore(store: store, now: { fixedNow })
        #expect(await tokens.clients().isEmpty)
        _ = try await tokens.create(named: "Fresh")
        #expect(await tokens.clients().count == 1)
    }

    @Test(.disabled(if: getuid() == 0, "root can read any file")) func anUnreadableFileIsSetAsideToo() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("mcp-state.json")
        try Data("{}".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let store = FileMCPStateStore(directory: directory)
        let state = try await store.load()
        #expect(state == .defaults)
        #expect(await store.loadIssue()?.kind == .unreadable)
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func unknownToolsAreIgnoredAndNewToolsTakeTheirDefault() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = """
        {"isServerOn": true, "port": 70000,
         "toolSwitches": {"list_apps": false, "read_doc": false, "delete_everything": true}}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("mcp-state.json"))
        let state = try await FileMCPStateStore(directory: directory).load()
        #expect(state.isServerOn)
        #expect(state.port == nil)
        #expect(state.toolSwitches["list_apps"] == false)
        #expect(state.toolSwitches["delete_everything"] == nil)
        #expect(state.toolSwitches["read_doc"] == nil)
        #expect(state.toolSwitches["list_reviews"] == true)
        #expect(state.toolSwitches["reply_to_review"] == false)
        #expect(state.clients.isEmpty)
    }

    @Test func concurrentUpdatesDoNotLoseEachOther() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileMCPStateStore(directory: directory)
        let tokens = TokenStore(store: store, now: { fixedNow })
        await withTaskGroup(of: Void.self) { group in
            for index in 0 ..< 10 {
                group.addTask { _ = try? await tokens.create(named: "Client \(index)") }
                group.addTask { _ = try? await store.update { $0.isServerOn = true } }
            }
        }
        #expect(await tokens.clients().count == 10)
        #expect(try await store.load().isServerOn)
    }

    // MARK: Set-aside handling

    @Test func anEarlierKeptFileIsNeverReplaced() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("mcp-state.json")
        try Data("first".utf8).write(to: file)
        _ = try await FileMCPStateStore(directory: directory, now: { fixedNow }).load()
        try Data("second".utf8).write(to: file)
        _ = try await FileMCPStateStore(directory: directory, now: { fixedNow }).load()
        let kept = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        #expect(kept.count == 2)
        #expect(kept.contains("mcp-state.corrupt.json"))
        #expect(try Data(contentsOf: directory.appendingPathComponent("mcp-state.corrupt.json")) == Data("first".utf8))
        let stamped = try #require(kept.first { $0 != "mcp-state.corrupt.json" })
        #expect(stamped.hasPrefix("mcp-state.corrupt-2026"))
        #expect(try Data(contentsOf: directory.appendingPathComponent(stamped)) == Data("second".utf8))
    }

    @Test func savingThrowsUntilTheBadFileHasBeenKept() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("mcp-state.json")
        try Data("garbage".utf8).write(to: file)
        let failing = Mutex(true)
        let store = FileMCPStateStore(directory: directory, now: { fixedNow }, move: { from, target in
            if failing.withLock({ $0 }) {
                throw CocoaError(.fileWriteNoPermission)
            }
            try FileManager.default.moveItem(at: from, to: target)
        })
        #expect(try await store.load() == .defaults)
        await #expect(throws: (any Error).self) { try await store.update { _ in } }
        #expect(try Data(contentsOf: file) == Data("garbage".utf8))
        failing.withLock { $0 = false }
        try await store.update { _ in }
        #expect(try Data(contentsOf: directory.appendingPathComponent("mcp-state.corrupt.json")) ==
            Data("garbage".utf8))
        #expect(try await FileMCPStateStore(directory: directory).load() == .defaults)
    }

    // MARK: Decoding fails closed

    struct Loaded {
        let state: MCPState
        let issue: MCPStateIssue?
        let directory: URL
    }

    private func load(_ json: String) async throws -> Loaded {
        let directory = makeTempDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(json.utf8).write(to: directory.appendingPathComponent("mcp-state.json"))
        let store = FileMCPStateStore(directory: directory)
        return try await Loaded(state: store.load(), issue: store.loadIssue(), directory: directory)
    }

    private static let hashA = String(repeating: "a", count: 64)
    private static let hashB = String(repeating: "b", count: 64)

    private func client(_ id: String, _ name: String, _ hash: String) -> String {
        "{\"id\": \"\(id)\", \"name\": \"\(name)\", \"tokenHash\": \"\(hash)\", \"created\": \"2026-12-01T10:00:00Z\"}"
    }

    @Test func theFileCarriesAVersionAndAMissingOneReadsAsOne() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try await FileMCPStateStore(directory: directory).update { _ in }
        let text = try String(contentsOf: directory.appendingPathComponent("mcp-state.json"), encoding: .utf8)
        #expect(text.contains("\"version\" : 2"))
        let loaded = try await load("{\"isServerOn\": true}")
        defer { try? FileManager.default.removeItem(at: loaded.directory) }
        #expect(loaded.state.isServerOn)
        #expect(loaded.issue == nil)
    }

    /// Before version 2 the reply tool could only reach sample data; its saved "on" must not let it
    /// post to a real store.
    @Test func anOlderFileNeverLeavesAWritingToolOn() async throws {
        let switches = "\"toolSwitches\": {\"reply_to_review\": true, \"list_apps\": false}"
        for version in ["", "\"version\": 1, "] {
            let old = try await load("{\(version)\(switches)}")
            defer { try? FileManager.default.removeItem(at: old.directory) }
            #expect(old.state.toolSwitches["reply_to_review"] == false)
            #expect(old.state.toolSwitches["list_apps"] == false)
            #expect(old.issue == nil)
        }
        let current = try await load("{\"version\": 2, \(switches)}")
        defer { try? FileManager.default.removeItem(at: current.directory) }
        #expect(current.state.toolSwitches["reply_to_review"] == true)
    }

    /// A file saved before request_analytics_reports existed leaves it off; an older one never turns it on.
    @Test func theAnalyticsToolStartsOffInAFileThatPredatesIt() async throws {
        let saved = try await load("{\"version\": 2, \"toolSwitches\": {\"reply_to_review\": true}}")
        defer { try? FileManager.default.removeItem(at: saved.directory) }
        #expect(saved.state.toolSwitches["request_analytics_reports"] == false)
        let old = try await load("{\"version\": 1, \"toolSwitches\": {\"request_analytics_reports\": true}}")
        defer { try? FileManager.default.removeItem(at: old.directory) }
        #expect(old.state.toolSwitches["request_analytics_reports"] == false)
    }

    @Test func aNewerVersionStartsEmptyAndOffAndIsKept() async throws {
        let loaded = try await load(
            "{\"version\": 3, \"isServerOn\": true, \"clients\": [\(client("1", "A", Self.hashA))]}"
        )
        defer { try? FileManager.default.removeItem(at: loaded.directory) }
        #expect(loaded.state == .defaults)
        #expect(loaded.issue?.kind == .unsupportedVersion)
        #expect(FileManager.default
            .fileExists(atPath: loaded.directory.appendingPathComponent("mcp-state.corrupt.json").path))
    }

    @Test func badClientsAreDropped() async throws {
        let clients = [
            client("1", "Good", Self.hashA),
            client("2", "\u{202E}\u{200B}", Self.hashB),
            client("3", "Short hash", "ab12"),
            client("4", "Upper hash", String(repeating: "A", count: 64)),
            client("5", "Non hex", String(repeating: "g", count: 64)),
            client("6", "  Spaced \\n Name  ", String(repeating: "c", count: 64))
        ].joined(separator: ",")
        let loaded = try await load("{\"clients\": [\(clients)]}")
        defer { try? FileManager.default.removeItem(at: loaded.directory) }
        #expect(loaded.issue?.kind == .clientsDropped)
        #expect(loaded.state.clients.map(\.id) == ["1", "6"])
        #expect(loaded.state.clients.map(\.name) == ["Good", "Spaced Name"])
    }

    @Test func duplicateIdsOrHashesMakeTheFileCorrupt() async throws {
        let sameId = "{\"clients\": [\(client("1", "A", Self.hashA)), \(client("1", "B", Self.hashB))]}"
        let sameHash = "{\"clients\": [\(client("1", "A", Self.hashA)), \(client("2", "B", Self.hashA))]}"
        for json in [sameId, sameHash] {
            let loaded = try await load(json)
            defer { try? FileManager.default.removeItem(at: loaded.directory) }
            #expect(loaded.state == .defaults)
            #expect(loaded.issue?.kind == .corrupt)
            #expect(FileManager.default
                .fileExists(atPath: loaded.directory.appendingPathComponent("mcp-state.corrupt.json").path))
        }
    }
}
