import DuostoreFeatures
import SwiftUI

@main
struct DuostoreApp: App {
    private let options: LaunchOptions
    @State private var scenarios: ScenarioController

    init() {
        let options = LaunchOptions.current
        self.options = options
        if options.isScripted {
            // Test and screenshot runs ignore the windows saved by an earlier run, as with
            // `-ApplePersistenceIgnoreState YES`: otherwise a saved state can open no window at all.
            let defaults = UserDefaults.standard
            var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments["ApplePersistenceIgnoreState"] = true
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }
        let model = AppModel(scenario: options.scenario, clock: options.clock)
        var host: MCPHost?
        if options.runsMCPServer {
            let owner = MCPHost(
                directory: options.mcpStateDirectory ?? MCPHost.defaultDirectory(),
                repositories: model.repositories,
                isSampleData: model.isSampleData,
                clock: options.clock
            )
            model.useServerRepository(owner.repository, canChange: owner.ownsState)
            host = owner
            Task {
                await owner.startIfSaved()
                await model.reload()
            }
        }
        _scenarios = State(initialValue: ScenarioController(scenario: options.scenario, model: model, host: host))
    }

    var body: some Scene {
        #if DEBUG
            mainWindow.commands {
                AppCommands(model: scenarios.model)
                DebugCommands(scenarios: scenarios)
            }
        #else
            mainWindow.commands {
                AppCommands(model: scenarios.model)
            }
        #endif
        aboutWindow
    }

    /// Opened from Duostore › About Duostore only: never at launch, never restored.
    private var aboutWindow: some Scene {
        Window("About Duostore", id: AboutView.windowID) {
            AboutView()
                .preferredColorScheme(.dark)
                .containerBackground(Theme.Color.window, for: .window)
                .windowMinimizeBehavior(.disabled)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultLaunchBehavior(.suppressed)
        .restorationBehavior(.disabled)
        .defaultPosition(.center)
    }

    private var mainWindow: some Scene {
        Window("Duostore", id: "main") {
            // No `containerBackground(for: .window)`: the root paints the whole window, and that
            // modifier adds an empty hosting view that the accessibility tree shows as a nameless group.
            root
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(MainWindowPlacement.defaultSize)
    }

    @ViewBuilder private var root: some View {
        #if DEBUG
            if options.gallery {
                ComponentGallery()
                    .frame(minWidth: RootView.minimumSize.width, minHeight: RootView.minimumSize.height)
            } else {
                RootView(scenarios: scenarios)
            }
        #else
            RootView(scenarios: scenarios)
        #endif
    }
}
