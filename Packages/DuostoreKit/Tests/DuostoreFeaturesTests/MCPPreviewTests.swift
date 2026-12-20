import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

/// 2026-12-01T10:00:00Z, the UI tests' frozen clock.
private let previewNow = Date(timeIntervalSince1970: 1_796_119_200)

/// This version ships no server: nothing may say or show that one is on.
@MainActor
struct MCPPreviewTests {
    @Test func previewCannotTurnTheServerOn() async throws {
        let app = AppModel(scenario: .sample, clock: { previewNow })
        await app.reload()
        let mcp = MCPModel(app: app, timeZone: .gmt)
        await mcp.load()
        #expect(!app.isMCPServerAvailable)
        #expect(!mcp.canToggleServer)
        await mcp.toggleServer()
        #expect(!mcp.isServerOn)
        #expect(mcp.serverStateText == "MCP server is off")
        let reachability = "Will be reachable from this Mac only, while Duostore is open or in the menu bar."
        #expect(mcp.reachabilityText == reachability)
        #expect(try await app.repositories.mcp.isServerOn() == false, "the preview never asks the repository")
        // Even a repository that says "on" is shown as off, here and in the sidebar.
        try? await app.repositories.mcp.setServerOn(true)
        await app.reload()
        await mcp.load()
        #expect(!mcp.isServerOn)
        #expect(!app.isMCPOn)
    }
}
