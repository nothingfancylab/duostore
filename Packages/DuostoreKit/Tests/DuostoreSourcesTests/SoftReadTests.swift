import DuostoreCore
@testable import DuostoreSources
import Testing

struct SoftReadTests {
    @Test func aReadThatWorksIsLoaded() async throws {
        let (state, value) = try await softRead { 7 }
        #expect(state == .loaded)
        #expect(value == 7)
    }

    @Test func aForbiddenReadIsNotAllowed() async throws {
        let (state, value): (ReadState, Int?) = try await softRead { throw SourceError.forbidden }
        #expect(state == .notAllowed)
        #expect(value == nil)
    }

    @Test(arguments: [SourceError.badResponse, .http(status: 500, code: nil)])
    func aBrokenReadIsUnreadable(error: SourceError) async throws {
        let (state, value): (ReadState, Int?) = try await softRead { throw error }
        #expect(state == .unreadable)
        #expect(value == nil)
    }

    @Test(arguments: [SourceError.offline, .unauthorized, .rateLimited(retryAfter: nil)])
    func anErrorThatMustFailTheSyncIsThrown(error: SourceError) async {
        await #expect(throws: error) {
            _ = try await softRead { () async throws -> Int in throw error }
        }
    }

    @Test func cancellationIsThrown() async {
        await #expect(throws: CancellationError.self) {
            _ = try await softRead { () async throws -> Int in throw CancellationError() }
        }
    }
}
