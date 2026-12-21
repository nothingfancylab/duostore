import DuostoreCore
import DuostoreDemo
@testable import DuostoreMCP
import Foundation

/// 2026-12-01T10:00:00Z
let fixedNow = Date(timeIntervalSince1970: 1_796_119_200)

let allToolNames = [
    "read_doc", "list_sources", "list_apps", "get_overview", "get_app_metrics", "get_source_report",
    "list_reviews", "list_saved_replies", "sync_now", "reply_to_review", "request_analytics_reports"
]

/// The state in memory only.
actor InMemoryMCPStateStore: MCPStateStore {
    private var state = MCPState.defaults

    func load() async throws -> MCPState {
        state
    }

    func transact<Value: Sendable>(_ body: MCPStateChange<Value>) async throws -> Value {
        var copy = state
        let step = try body(&copy)
        state = copy
        return step.value
    }
}

struct Harness {
    let repositories: Repositories
    let router: ToolRouter
    let settings: InMemoryToolSettings
    let activity: ActivityLog
    let docs = DocRegistry()

    init(_ scenario: DemoScenario = .sample, isLive: Bool = false) {
        let repositories = Demo.repositories(scenario, now: fixedNow)
        let settings = InMemoryToolSettings()
        let activity = ActivityLog(now: { fixedNow })
        self.repositories = repositories
        self.settings = settings
        self.activity = activity
        router = ToolRouter(
            repositories: repositories, docs: DocRegistry(), settings: settings, activity: activity,
            isLive: { isLive }, now: { fixedNow }
        )
    }

    func set(_ tool: String, on isOn: Bool) async {
        try? await settings.setOn(tool, isOn)
    }

    func hash(of tool: String) -> String {
        docs.document(for: tool)?.hash ?? ""
    }

    /// Calls a tool with the right `docHash` added to `arguments`.
    func call(_ tool: String, _ arguments: [String: JSONValue] = [:], client: String? = "Test") async -> ToolOutcome {
        var all = arguments
        if tool != "read_doc" {
            all["docHash"] = .string(hash(of: tool))
        }
        return await router.call(tool, arguments: .object(all), client: client)
    }
}

func json(_ outcome: ToolOutcome) throws -> JSONValue {
    try JSONDecoder().decode(JSONValue.self, from: Data(outcome.text.utf8))
}
