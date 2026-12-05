import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Synchronization
import Testing

/// Counts the steps the token store asks of the state store.
actor CountingStore: MCPStateStore {
    private let inner = InMemoryMCPStateStore()
    private(set) var steps = 0
    private(set) var loads = 0

    func load() async throws -> MCPState {
        loads += 1
        return try await inner.load()
    }

    func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value {
        steps += 1
        return try await inner.transact(body)
    }

    func reset() {
        steps = 0
        loads = 0
    }
}

final class TestClock: Sendable {
    private let time = Mutex(fixedNow)

    var now: Date {
        time.withLock { $0 }
    }

    func advance(_ seconds: TimeInterval) {
        time.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}

actor Flag {
    private(set) var isSet = false

    func set() {
        isSet = true
    }
}

struct TokenStoreAtomicityTests {
    @Test func authenticationIsExactlyOneStep() async throws {
        let counting = CountingStore()
        let tokens = TokenStore(store: counting, now: { fixedNow })
        let token = try await tokens.create(named: "A")
        await counting.reset()
        #expect(await tokens.client(for: token) != nil)
        #expect(await counting.steps == 1)
        #expect(await counting.loads == 0)
    }

    @Test func aRevokedClientIsNeverReturnedToACallThatStartedAfterTheRevoke() async {
        let tokens = TokenStore(store: InMemoryMCPStateStore(), now: { fixedNow })
        let violations = Mutex(0)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 200 {
                group.addTask {
                    guard let token = try? await tokens.create(named: "Race"),
                          let id = await tokens.client(for: token)?.id
                    else {
                        violations.withLock { $0 += 1 }
                        return
                    }
                    let revoked = Flag()
                    await withTaskGroup(of: Void.self) { inner in
                        inner.addTask {
                            try? await tokens.revoke(id)
                            await revoked.set()
                        }
                        for _ in 0 ..< 3 {
                            inner.addTask {
                                let after = await revoked.isSet
                                let result = await tokens.client(for: token)
                                if after, result != nil {
                                    violations.withLock { $0 += 1 }
                                }
                            }
                        }
                    }
                    if await tokens.client(for: token) != nil {
                        violations.withLock { $0 += 1 }
                    }
                }
            }
        }
        #expect(violations.withLock { $0 } == 0)
        #expect(await tokens.clients().isEmpty)
    }

    @Test func manyAuthenticationsWriteAtMostOnce() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileMCPStateStore(directory: directory)
        let tokens = TokenStore(store: store, now: { fixedNow })
        let token = try await tokens.create(named: "Busy")
        let before = await store.writeCount
        for _ in 0 ..< 100 {
            #expect(await tokens.client(for: token) != nil)
        }
        #expect(await store.writeCount - before <= 1)
        #expect(await tokens.clients().first?.lastUsed == fixedNow)
    }

    @Test func lastUsedIsSavedAgainOnlyAfterAMinute() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let clock = TestClock()
        let store = FileMCPStateStore(directory: directory)
        let tokens = TokenStore(store: store, now: { clock.now })
        let token = try await tokens.create(named: "A")
        _ = await tokens.client(for: token)
        let first = await store.writeCount
        clock.advance(30)
        _ = await tokens.client(for: token)
        #expect(await store.writeCount == first)
        #expect(await tokens.clients().first?.lastUsed == clock.now)
        clock.advance(31)
        _ = await tokens.client(for: token)
        #expect(await store.writeCount == first + 1)
    }

    @Test func aRevokeAndASettingReachTheDiskAtOnce() async throws {
        let directory = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FileMCPStateStore(directory: directory)
        let tokens = TokenStore(store: store, now: { fixedNow })
        let token = try await tokens.create(named: "A")
        let file = directory.appendingPathComponent("mcp-state.json")
        #expect(try Data(contentsOf: file).range(of: Data(TokenHasher.hash(token).utf8)) != nil)
        let id = try #require(await tokens.client(for: token)).id
        try await tokens.revoke(id)
        #expect(try Data(contentsOf: file).range(of: Data(TokenHasher.hash(token).utf8)) == nil)
        try await tokens.setOn("reply_to_review", true)
        let text = try #require(String(bytes: Data(contentsOf: file), encoding: .utf8))
        #expect(text.contains("\"reply_to_review\" : true"))
    }
}
