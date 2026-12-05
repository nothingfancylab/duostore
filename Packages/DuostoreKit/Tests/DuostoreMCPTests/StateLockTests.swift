import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

struct StateLockTests {
    @Test func aSecondHolderOnTheSameDirectoryFailsUntilTheFirstIsReleased() {
        let directory = makeTempDirectory().appendingPathComponent("state")
        defer { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        var first = StateLock(directory: directory)
        #expect(first != nil)
        #expect(StateLock(directory: directory) == nil)
        first = nil
        let next = StateLock(directory: directory)
        #expect(next != nil)
        #expect(StateLock(directory: directory) == nil)
        withExtendedLifetime(next) {}
    }

    @Test func differentDirectoriesDoNotBlockEachOther() {
        let one = makeTempDirectory()
        let two = makeTempDirectory()
        defer {
            try? FileManager.default.removeItem(at: one)
            try? FileManager.default.removeItem(at: two)
        }
        let first = StateLock(directory: one)
        let second = StateLock(directory: two)
        #expect(first != nil)
        #expect(second != nil)
        withExtendedLifetime((first, second)) {}
    }
}

struct ManagedElsewhereRepositoryTests {
    @Test func itShowsTheNoticeAndRefusesEveryChange() async throws {
        let repository = ManagedElsewhereRepository()
        #expect(await repository.notice() == MCPError.managedElsewhereMessage)
        #expect(try await repository.isServerOn() == false)
        #expect(try await repository.clients().isEmpty)
        await #expect(throws: MCPError.managedElsewhere) { try await repository.setServerOn(true) }
        await #expect(throws: MCPError.managedElsewhere) { try await repository.createClient(named: "A") }
        await #expect(throws: MCPError.managedElsewhere) { try await repository.revokeClient("x") }
        await #expect(throws: MCPError.managedElsewhere) { try await repository.setTool("list_apps", on: false) }
    }
}
