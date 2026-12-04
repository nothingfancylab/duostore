import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

/// 2026-12-01T10:00:00Z, the UI tests' frozen clock.
private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200)

@MainActor
private func loadedMCP(_ scenario: DemoScenario) async -> (AppModel, MCPModel) {
    let app = AppModel(scenario: scenario, clock: { fixedNow })
    await app.reload()
    let mcp = MCPModel(app: app, timeZone: .gmt)
    await mcp.load()
    return (app, mcp)
}

/// A hand-filled MCP repository for list sizes the demo data does not have.
private final class StubMCP: MCPRepository {
    private let state: Mutex<(on: Bool, tools: [MCPTool])>
    let stubClients: [MCPClient]
    let stubActivity: [MCPActivity]
    let gate: Gate?
    let serverGate: Gate?
    let failsWrites: Bool
    let failsServer: Bool
    let failsLoads: Mutex<Bool>
    let serverCalls = Mutex(0)

    init(
        clients: [MCPClient] = [], activity: [MCPActivity] = [], tools: [MCPTool] = [], gate: Gate? = nil,
        serverGate: Gate? = nil, failsWrites: Bool = false, failsServer: Bool = false
    ) {
        self.failsServer = failsServer
        state = Mutex((on: false, tools: tools))
        stubClients = clients
        stubActivity = activity
        self.gate = gate
        self.serverGate = serverGate
        self.failsWrites = failsWrites
        failsLoads = Mutex(false)
    }

    func isServerOn() async throws -> Bool {
        state.withLock { $0.on }
    }

    func setServerOn(_ isOn: Bool) async throws {
        serverCalls.withLock { $0 += 1 }
        await serverGate?.wait()
        if failsServer {
            throw StubError.failed
        }
        state.withLock { $0.on = isOn }
    }

    func tools() async throws -> [MCPTool] {
        await gate?.wait()
        if failsLoads.withLock({ $0 }) {
            throw StubError.failed
        }
        return state.withLock { $0.tools }
    }

    func setTool(_ name: String, on isOn: Bool) async throws {
        if failsWrites {
            throw StubError.failed
        }
        state.withLock { state in
            if let index = state.tools.firstIndex(where: { $0.name == name }) {
                state.tools[index].isOn = isOn
            }
        }
    }

    func clients() async throws -> [MCPClient] {
        stubClients
    }

    func activity() async throws -> [MCPActivity] {
        stubActivity
    }

    func address() async throws -> String {
        "http://127.0.0.1:1/mcp"
    }
}

private enum StubError: Error {
    case failed
}

private let stubTools = [
    MCPTool(name: "list_apps", summary: "Apps.", writes: false, isOn: true),
    MCPTool(name: "reply_to_review", summary: "Replies.", writes: true, isOn: false)
]

@MainActor
private func replacingMCP(_ app: AppModel, _ mcp: any MCPRepository) {
    let base = app.repositories
    app.repositories = Repositories(
        apps: base.apps, metrics: base.metrics, reviews: base.reviews, sources: base.sources, mcp: mcp
    )
}

private func activity(_ count: Int) -> [MCPActivity] {
    // Oldest first on purpose: the model sorts newest first.
    (0 ..< count).map { index in
        MCPActivity(id: "a\(index)", date: fixedNow.addingTimeInterval(Double(index - count) * 60),
                    tool: "list_reviews", summary: "Result \(index)", wrote: false)
    }
}

private func clients(_ count: Int) -> [MCPClient] {
    (0 ..< count).map { MCPClient(id: "c\($0)", name: "Client \($0)", lastUsed: nil) }
}

@MainActor
struct MCPModelTests {
    @Test func sampleToolsInDesignOrder() async {
        let (_, mcp) = await loadedMCP(.sample)
        #expect(mcp.tools.map(\.name) == [
            "list_apps", "get_overview", "get_app_metrics", "list_reviews", "list_saved_replies", "reply_to_review"
        ])
        #expect(mcp.tools.prefix(5).allSatisfy { $0.isOn })
        #expect(mcp.tools.last?.isOn == false)
        #expect(mcp.address == "http://127.0.0.1:8765/mcp")
        #expect(mcp.hasLoaded)
    }

    @Test func serverStartsOff() async {
        let (app, mcp) = await loadedMCP(.sample)
        #expect(!mcp.isServerOn)
        #expect(mcp.serverStateText == "MCP server is off")
        #expect(!app.isMCPOn)
    }

    @Test func writingToolNeedsConfirmation() async {
        let (_, mcp) = await loadedMCP(.sample)
        await mcp.setTool("reply_to_review", on: true)
        #expect(mcp.tools.last?.isOn == false)
        #expect(mcp.pendingWriteTool?.name == "reply_to_review")
        await mcp.confirmPendingWriteTool()
        #expect(mcp.tools.last?.isOn == true)
        #expect(mcp.pendingWriteTool == nil)
        // The repository keeps it: a reload still shows it on.
        await mcp.load()
        #expect(mcp.tools.last?.isOn == true)
    }

    @Test func cancellingLeavesTheWritingToolOff() async {
        let (_, mcp) = await loadedMCP(.sample)
        await mcp.setTool("reply_to_review", on: true)
        mcp.cancelPendingWriteTool()
        #expect(mcp.pendingWriteTool == nil)
        #expect(mcp.tools.last?.isOn == false)
        await mcp.load()
        #expect(mcp.tools.last?.isOn == false)
    }

    @Test func writingToolSwitchesOffWithoutConfirmation() async {
        let (_, mcp) = await loadedMCP(.sample)
        await mcp.setTool("reply_to_review", on: true)
        await mcp.confirmPendingWriteTool()
        await mcp.setTool("reply_to_review", on: false)
        #expect(mcp.pendingWriteTool == nil)
        #expect(mcp.tools.last?.isOn == false)
    }

    @Test func readToolSwitchesWithoutConfirmation() async {
        let (_, mcp) = await loadedMCP(.sample)
        await mcp.setTool("list_apps", on: false)
        #expect(mcp.pendingWriteTool == nil)
        #expect(mcp.tools.first?.isOn == false)
        await mcp.setTool("list_apps", on: true)
        #expect(mcp.tools.first?.isOn == true)
    }

    @Test func loadKeepsAPendingConfirmation() async {
        let (_, mcp) = await loadedMCP(.sample)
        await mcp.setTool("reply_to_review", on: true)
        await mcp.load()
        #expect(mcp.pendingWriteTool?.name == "reply_to_review")
    }

    /// Once the server ships (`isMCPServerAvailable`), the switch works as before.
    @Test func toggleServerFlipsEverything() async {
        let (app, mcp) = await loadedMCP(.sample)
        app.isMCPServerAvailable = true
        #expect(mcp.canToggleServer)
        #expect(mcp.reachabilityText == "Reachable from this Mac only. Runs while the app is open.")
        await mcp.toggleServer()
        #expect(mcp.isServerOn)
        #expect(mcp.serverStateText == "MCP server is on")
        #expect(app.isMCPOn)
        await mcp.toggleServer()
        #expect(!mcp.isServerOn)
        #expect(mcp.serverStateText == "MCP server is off")
        #expect(!app.isMCPOn)
    }

    @Test func everyServerFailureIsCounted() async {
        let (app, mcp) = await loadedMCP(.sample)
        app.isMCPServerAvailable = true
        replacingMCP(app, StubMCP(failsServer: true))
        await mcp.toggleServer()
        #expect(mcp.serverFailureCount == 1)
        await mcp.toggleServer()
        #expect(mcp.serverFailureCount == 2)
        #expect(mcp.serverError == MCPModel.changeFailureMessage)
        #expect(!mcp.isServerOn)
    }

    @Test func emptyScenarioHasNoClientsOrActivity() async {
        let (_, mcp) = await loadedMCP(.empty)
        #expect(mcp.clients.isEmpty)
        #expect(mcp.activity.isEmpty)
        #expect(mcp.visibleActivity.isEmpty)
        #expect(!mcp.hasMoreActivity)
    }

    @Test func activityShowsTwentyAtATimeNewestFirst() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        replacingMCP(app, StubMCP(activity: activity(45)))
        let mcp = MCPModel(app: app)
        await mcp.load()
        #expect(mcp.visibleActivity.count == 20)
        #expect(mcp.visibleActivity.first?.id == "a44")
        #expect(mcp.hasMoreActivity)
        #expect(mcp.nextActivityPage == 20)
        mcp.showMoreActivity()
        #expect(mcp.visibleActivity.count == 40)
        #expect(mcp.nextActivityPage == 5)
        mcp.showMoreActivity()
        #expect(mcp.visibleActivity.count == 45)
        #expect(!mcp.hasMoreActivity)
        #expect(mcp.visibleActivity.last?.id == "a0")
    }

    @Test func stressHasEnoughToPage() async {
        let (_, mcp) = await loadedMCP(.stress)
        #expect(mcp.activity.count == 45)
        #expect(mcp.visibleActivity.count == 20)
        #expect(mcp.hasMoreActivity)
        #expect(mcp.clients.count == 13)
    }

    @Test func sampleActivityNamesItsClient() async {
        let (_, mcp) = await loadedMCP(.sample)
        #expect(mcp.activity.map(\.client) == ["Desktop agent", "Desktop agent", "Terminal agent"])
        #expect(mcp.clients.count == 2)
    }

    @Test func clientsZeroOneAndMany() async {
        for count in [0, 1, 30] {
            let app = AppModel(scenario: .sample, clock: { fixedNow })
            replacingMCP(app, StubMCP(clients: clients(count)))
            let mcp = MCPModel(app: app)
            await mcp.load()
            #expect(mcp.clients.count == count)
        }
    }

    @Test func cancelBumpsTheSwitchRevision() async {
        let (_, mcp) = await loadedMCP(.sample)
        let before = mcp.switchRevision
        await mcp.setTool("reply_to_review", on: true)
        // Asking puts the switch back to off while the confirmation is open.
        #expect(mcp.switchRevision == before + 1)
        mcp.cancelPendingWriteTool()
        #expect(mcp.switchRevision == before + 2)
    }

    @Test func successfulSwitchKeepsTheRevision() async {
        let (_, mcp) = await loadedMCP(.sample)
        let before = mcp.switchRevision
        await mcp.setTool("list_apps", on: false)
        #expect(mcp.switchRevision == before)
        await mcp.setTool("reply_to_review", on: true)
        #expect(mcp.switchRevision == before + 1)
        await mcp.confirmPendingWriteTool()
        #expect(mcp.switchRevision == before + 1)
        #expect(mcp.tools.last?.isOn == true)
    }

    @Test func failedSaveLeavesToolsAndReports() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        replacingMCP(app, StubMCP(tools: stubTools, failsWrites: true))
        let mcp = MCPModel(app: app)
        await mcp.load()
        let before = mcp.switchRevision
        await mcp.setTool("list_apps", on: false)
        #expect(mcp.tools == stubTools)
        #expect(mcp.changeError == MCPModel.changeFailureMessage)
        #expect(mcp.switchRevision == before + 1)
        await mcp.setTool("reply_to_review", on: true)
        await mcp.confirmPendingWriteTool()
        #expect(mcp.tools == stubTools)
        // +1 for the request (switch held off while asking), +1 for the failed save.
        #expect(mcp.switchRevision == before + 3)
        #expect(mcp.changeFailureCount == 2)
    }

    @Test func toggleWhileTogglingIsIgnored() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        let gate = Gate()
        let stub = StubMCP(serverGate: gate)
        replacingMCP(app, stub)
        app.isMCPServerAvailable = true
        let mcp = MCPModel(app: app)
        await mcp.load()
        let first = Task { await mcp.toggleServer() }
        await gate.untilEntered()
        #expect(mcp.isTogglingServer)
        // The second toggle returns at once while the first is held. Waiting for it with a bound
        // (which opens the gate on time-out) orders the two without relying on one yield, and a
        // missing guard fails instead of hanging.
        let second = Task { await mcp.toggleServer() }
        let secondReturnedWhileHeld = await gate.finishes(second, within: .seconds(10))
        #expect(secondReturnedWhileHeld)
        gate.open()
        await first.value
        #expect(stub.serverCalls.withLock { $0 } == 1)
        #expect(mcp.isServerOn)
        #expect(!mcp.isTogglingServer)
    }

    @Test func failedReloadKeepsDataAndReports() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        let stub = StubMCP(tools: stubTools)
        replacingMCP(app, stub)
        let mcp = MCPModel(app: app)
        await mcp.load()
        stub.failsLoads.withLock { $0 = true }
        await mcp.load()
        #expect(mcp.hasLoaded)
        #expect(mcp.tools == stubTools)
        #expect(mcp.loadError == MCPModel.failureMessage)
        stub.failsLoads.withLock { $0 = false }
        await mcp.load()
        #expect(mcp.loadError == nil)
    }
}

@MainActor
extension MCPModelTests {
    @Test func staleLoadIsNotApplied() async {
        let (app, mcp) = await loadedMCP(.sample)
        let gate = Gate()
        mcp.loadWillApply = {
            mcp.loadWillApply = nil
            await gate.wait()
        }
        let old = Task { await mcp.load() }
        await gate.untilEntered()
        replacingMCP(app, StubMCP(activity: activity(3)))
        let fresh = Task { await mcp.load() }
        await fresh.value
        gate.open()
        await old.value
        // The stub has no tools; the stale sample load had six.
        #expect(mcp.tools.isEmpty)
        #expect(mcp.address == "http://127.0.0.1:1/mcp")
    }

    @Test func cancelledLoadKeepsPreviousState() async {
        let (app, mcp) = await loadedMCP(.sample)
        let gate = Gate()
        replacingMCP(app, StubMCP(gate: gate))
        let task = Task { await mcp.load() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(mcp.tools.count == 6)
        #expect(mcp.address == "http://127.0.0.1:8765/mcp")
        #expect(mcp.loadError == nil)
    }

    @Test func loadStartedBeforeASwitchDoesNotUndoIt() async {
        let (_, mcp) = await loadedMCP(.sample)
        let gate = Gate()
        mcp.loadWillApply = {
            mcp.loadWillApply = nil
            await gate.wait()
        }
        let old = Task { await mcp.load() }
        await gate.untilEntered()
        await mcp.setTool("list_apps", on: false)
        gate.open()
        await old.value
        #expect(mcp.tools.first?.isOn == false)
    }
}
