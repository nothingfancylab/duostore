import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

struct FailClosedTests {
    private struct Rig {
        let directory = makeTempDirectory()
        let store: FileMCPStateStore
        let tokens: TokenStore

        init() {
            store = FileMCPStateStore(directory: directory)
            tokens = TokenStore(store: store, now: { fixedNow })
        }

        func cleanUp() {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    @Test func aRevokeTakesEffectEvenWhenItsSaveFails() async throws {
        let rig = Rig()
        defer { rig.cleanUp() }
        let token = try await rig.tokens.create(named: "A")
        let id = try #require(await rig.tokens.client(for: token)).id
        await rig.store.failWrites(true)
        await #expect(throws: (any Error).self) { try await rig.tokens.revoke(id) }
        #expect(await rig.tokens.client(for: token) == nil)
        #expect(await rig.tokens.clients().isEmpty)
        await rig.store.failWrites(false)
        try await rig.tokens.setOn("list_apps", true)
        let fresh = try await FileMCPStateStore(directory: rig.directory).load()
        #expect(fresh.clients.isEmpty)
    }

    @Test func aToolSwitchedOffStaysOffWhenItsSaveFailsButOnDoesNot() async throws {
        let rig = Rig()
        defer { rig.cleanUp() }
        await rig.store.failWrites(true)
        await #expect(throws: (any Error).self) { try await rig.tokens.setOn("list_apps", false) }
        #expect(await rig.tokens.isOn("list_apps") == false)
        await #expect(throws: (any Error).self) { try await rig.tokens.setOn("reply_to_review", true) }
        #expect(await rig.tokens.isOn("reply_to_review") == false)
        await rig.store.failWrites(false)
        try await rig.tokens.setOn("get_overview", false)
        let fresh = try await FileMCPStateStore(directory: rig.directory).load()
        #expect(fresh.toolSwitches["list_apps"] == false)
        #expect(fresh.toolSwitches["reply_to_review"] == false)
    }

    @Test func theServerSwitchedOffStaysOffWhenItsSaveFails() async throws {
        let rig = Rig()
        defer { rig.cleanUp() }
        try await rig.store.update { $0.isServerOn = true }
        await rig.store.failWrites(true)
        await #expect(throws: (any Error).self) {
            try await rig.store.update(failClosed: true) { $0.isServerOn = false }
        }
        #expect(try await rig.store.load().isServerOn == false)
        await #expect(throws: (any Error).self) { try await rig.store.update { $0.isServerOn = true } }
        #expect(try await rig.store.load().isServerOn == false)
    }

    @Test func aCreateWhoseSaveFailsLeavesNoClient() async throws {
        let rig = Rig()
        defer { rig.cleanUp() }
        await rig.store.failWrites(true)
        await #expect(throws: (any Error).self) { try await rig.tokens.create(named: "A") }
        #expect(await rig.tokens.clients().isEmpty)
    }

    @Test func aFailedLastUsedSaveIsRetriedAtTheNextAuthentication() async throws {
        let rig = Rig()
        defer { rig.cleanUp() }
        let token = try await rig.tokens.create(named: "A")
        let before = await rig.store.writeCount
        await rig.store.failWrites(true)
        #expect(await rig.tokens.client(for: token) != nil)
        #expect(await rig.store.writeCount == before)
        await rig.store.failWrites(false)
        #expect(await rig.tokens.client(for: token) != nil)
        #expect(await rig.store.writeCount == before + 1)
        let saved = try await FileMCPStateStore(directory: rig.directory).load()
        #expect(saved.clients.first?.lastUsed == fixedNow)
    }

    @Test func clientsDroppedAtLoadAreRepairedOnDiskAndReportedByCount() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let good = String(repeating: "a", count: 64)
        let json = """
        {"clients": [
          {"id": "1", "name": "Good", "tokenHash": "\(good)", "created": "2026-12-01T10:00:00Z"},
          {"id": "2", "name": "Secret Name", "tokenHash": "short", "created": "2026-12-01T10:00:00Z"},
          {"id": "3", "name": "\u{200B}", "tokenHash": "\(good.replacingOccurrences(of: "a", with: "b"))",
           "created": "2026-12-01T10:00:00Z"}]}
        """
        try Data(json.utf8).write(to: directory.appendingPathComponent("mcp-state.json"))
        let store = FileMCPStateStore(directory: directory)
        #expect(try await store.load().clients.map(\.id) == ["1"])
        let issue = try #require(await store.loadIssue())
        #expect(issue.kind == .clientsDropped)
        #expect(issue.message.hasPrefix("2 saved clients"))
        #expect(!issue.message.contains("Secret"))
        let bytes = try String(
            bytes: Data(contentsOf: directory.appendingPathComponent("mcp-state.json")),
            encoding: .utf8
        )
        #expect(try #require(bytes).contains("Secret Name") == false)
        #expect(try await FileMCPStateStore(directory: directory).loadIssue() == nil)
    }
}
