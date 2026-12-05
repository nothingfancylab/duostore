import DuostoreDemo
import DuostoreFeatures
import Observation

/// Remembers which demo scenario is showing, so the Debug menu can mark it, and is the one
/// place that switches what the app shows (Debug menu, "Explore with sample data", "Show My Data"
/// and a successful connect), so the MCP server always reads the same data as the screens.
@MainActor
@Observable
final class ScenarioController {
    /// nil while the person's own data shows.
    private(set) var current: DemoScenario?
    let model: AppModel
    /// The MCP server's host; nil in the interface preview.
    let host: MCPHost?

    init(scenario: DemoScenario?, model: AppModel, host: MCPHost? = nil) {
        current = scenario
        self.model = model
        self.host = host
    }

    func use(_ scenario: DemoScenario) {
        current = scenario
        model.use(scenario)
        host?.use(model.repositories, isSampleData: model.isSampleData)
    }

    /// Back to the person's own data; nothing happens when it is already showing or there is none.
    func useOwnData() {
        guard model.canShowOwnData else { return }
        current = nil
        model.useOwnData()
        host?.use(model.repositories, isSampleData: false)
    }
}
