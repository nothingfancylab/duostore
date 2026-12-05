#if DEBUG
    import DuostoreDemo
    import SwiftUI

    /// Debug builds only: a "Debug" menu to switch the demo scenario.
    struct DebugCommands: Commands {
        let scenarios: ScenarioController

        var body: some Commands {
            CommandMenu("Debug") {
                Menu("Scenario") {
                    Toggle("My Data", isOn: Binding(
                        get: { scenarios.current == nil },
                        set: { _ in scenarios.useOwnData() }
                    ))
                    .disabled(scenarios.current != nil && !scenarios.model.canShowOwnData)
                    Divider()
                    ForEach(DemoScenario.allCases, id: \.self) { scenario in
                        Toggle(scenario.menuTitle, isOn: Binding(
                            get: { scenarios.current == scenario },
                            set: { _ in
                                guard scenarios.current != scenario else { return }
                                scenarios.use(scenario)
                            }
                        ))
                    }
                }
                Divider()
                Button("Show Connect Sheet") {
                    scenarios.model.isConnectSheetPresented = true
                }
            }
        }
    }

    extension DemoScenario {
        /// Menu title for the scenario.
        var menuTitle: String {
            switch self {
            case .empty: "Empty"
            case .firstSync: "First sync"
            case .sample: "Sample"
            case .stress: "Stress"
            }
        }
    }
#endif
