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

    init(scenario: DemoScenario, model: AppModel) {
        current = scenario
        self.model = model
    }

    func use(_ scenario: DemoScenario) {
        current = scenario
        model.use(scenario)
    }
}
