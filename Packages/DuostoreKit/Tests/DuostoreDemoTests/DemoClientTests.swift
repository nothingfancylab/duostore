import DuostoreCore
@testable import DuostoreDemo
import Foundation
import Testing

struct DemoClientTests {
    @Test func clientIdsAreNeverReused() async throws {
        let mcp = Demo.repositories(.sample, now: Date(timeIntervalSince1970: 1_796_119_200)).mcp
        _ = try await mcp.createClient(named: "One")
        _ = try await mcp.createClient(named: "Two")
        let created = try await mcp.clients().filter { $0.id.hasPrefix("demo-client-") }
        let first = try #require(created.first).id
        try await mcp.revokeClient(first)
        _ = try await mcp.createClient(named: "Three")
        let ids = try await mcp.clients().filter { $0.id.hasPrefix("demo-client-") }.map(\.id)
        #expect(ids.count == 2)
        #expect(Set(ids + [first]).count == 3)
    }
}
