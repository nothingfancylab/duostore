import DuostoreDemo
import DuostoreFeatures
import Observation

/// Remembers which demo scenario is showing, so the Debug menu can mark it, and is the one
/// place that switches scenario (Debug menu and "Explore with sample data").
@MainActor
@Observable
final class ScenarioController {
    private(set) var current: DemoScenario
    let model: AppModel
    /// The MCP server's host; nil in the interface preview.
    let host: MCPHost?

    init(scenario: DemoScenario, model: AppModel, host: MCPHost? = nil) {
        current = scenario
        self.model = model
        self.host = host
    }

    func use(_ scenario: DemoScenario) {
        current = scenario
        model.use(scenario)
        host?.use(model.repositories, isSampleData: model.isSampleData)
    }
}
