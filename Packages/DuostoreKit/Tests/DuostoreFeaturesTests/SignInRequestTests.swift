import DuostoreCore
@testable import DuostoreFeatures
import Foundation
import Testing

@MainActor
struct SignInRequestTests {
    private let request = MCPSignInRequest(id: "r1", clientName: "Claude Code", redirectHost: "localhost")

    private func app(with stub: StubMCP) -> AppModel {
        let app = AppModel(scenario: .sample, clock: { Date(timeIntervalSince1970: 1_796_119_200) })
        app.useServerRepository(stub)
        return app
    }

    @Test func aRequestOpensTheMCPScreenAndClosesThePalette() {
        let app = app(with: StubMCP())
        app.isPalettePresented = true
        app.presentSignIn(request)
        #expect(app.route == .mcp)
        #expect(!app.isPalettePresented)
        #expect(app.visibleSignInRequest == request)
        app.presentSignIn(nil)
        #expect(app.signInRequest == nil)
        #expect(app.route == .mcp)
    }

    @Test func anotherSheetHidesTheRequestUntilItCloses() {
        let app = app(with: StubMCP())
        app.isTokenSheetPresented = true
        app.presentSignIn(request)
        #expect(app.visibleSignInRequest == nil)
        app.isTokenSheetPresented = false
        app.isConnectSheetPresented = true
        #expect(app.visibleSignInRequest == nil)
        app.isConnectSheetPresented = false
        #expect(app.visibleSignInRequest == request)
    }

    @Test func theAnswerIsSentOnceAndALaterOneIsIgnored() async {
        let stub = StubMCP()
        let app = app(with: stub)
        app.presentSignIn(request)
        await app.decideSignIn("r1", allow: true)
        await app.decideSignIn("r1", allow: false)
        await app.decideSignIn("other", allow: true)
        #expect(stub.decisions.withLock { $0 } == ["r1:true"])
        #expect(app.signInRequest == nil)
    }

    @Test func theAddByAddressLineHoldsTheAddressAndNoToken() async {
        let app = app(with: StubMCP())
        let mcp = MCPModel(app: app, timeZone: .gmt)
        await mcp.load()
        #expect(mcp
            .addByAddressLine(for: .claudeCode) == "claude mcp add --transport http duostore http://127.0.0.1:1/mcp")
    }
}
