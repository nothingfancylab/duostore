import AppKit
import DuostoreDemo
import DuostoreFeatures
import DuostoreSources
import SwiftUI

@main
struct DuostoreApp: App {
    @NSApplicationDelegateAdaptor(AppLifecycle.self) private var appLifecycle
    private let options: LaunchOptions
    @State private var scenarios: ScenarioController
    /// The menu bar panel's figures, over the same `AppModel` as the window.
    @State private var menuBar: MenuBarModel
    /// Holds the display currency; a scripted run's never syncs, so its choice changes nothing shown.
    private let settingsSync: SourceSync

    init() {
        let options = LaunchOptions.current
        self.options = options
        AppLifecycle.keepsRunningInMenuBar = options.keepsRunningInMenuBar
        if options.isScripted {
            // Test and screenshot runs ignore the windows saved by an earlier run, as with
            // `-ApplePersistenceIgnoreState YES`: otherwise a saved state can open no window at all.
            let defaults = UserDefaults.standard
            var arguments = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
            arguments["ApplePersistenceIgnoreState"] = true
            defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        }
        let (model, sync) = Self.makeModel(options)
        settingsSync = sync ?? (model.connections as? SourceSync)
            ?? SourceSync(secrets: InMemorySecretStore(), transport: RefusingTransport(), now: options.clock)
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
                // The first load in a normal run: it does not wait for the main window, which may be closed.
                await model.reload()
            }
            Task {
                // A client asks to sign in: the app comes forward and the MCP screen asks the person.
                for await request in owner.signInRequests {
                    model.presentSignIn(request)
                    if request != nil {
                        SignInPresenter.bringForward()
                    }
                }
            }
        }
        if let sync {
            Task {
                // Subscribed before the first sync starts, so its progress and its end both reload.
                let updates = await sync.updates()
                Task { await sync.start() }
                for await _ in updates where model.isShowingOwnData {
                    await model.reload()
                }
            }
        }
        _scenarios = State(initialValue: ScenarioController(
            scenario: sync == nil ? options.scenario : nil, model: model, host: host
        ))
        _menuBar = State(initialValue: Self.makeMenuBar(model, options))
    }

    /// The menu bar panel's model. Where the item shows it is kept current from launch, window or not;
    /// the panel reloads the app's state each time it opens, which reloads this model too.
    private static func makeMenuBar(_ model: AppModel, _ options: LaunchOptions) -> MenuBarModel {
        let menuBar = MenuBarModel(app: model)
        if options.keepsRunningInMenuBar {
            Task { await menuBar.run() }
        }
        return menuBar
    }

    /// A normal run shows the person's own data, stored on this Mac between launches, and syncs it. A scripted
    /// run (tests, screenshots) shows the demo scenario and touches neither the Keychain, the stored data nor
    /// the network: its connect form is
    /// backed by a store in memory and a transport that refuses every request, and nothing syncs.
    private static func makeModel(_ options: LaunchOptions) -> (AppModel, SourceSync?) {
        guard !options.isScripted else {
            let model = AppModel(scenario: options.scenario, clock: options.clock)
            model.connections = SourceSync(
                secrets: InMemorySecretStore(), transport: RefusingTransport(), now: options.clock
            )
            return (model, nil)
        }
        let transport = URLSessionTransport()
        let sync = SourceSync(
            secrets: KeychainSecretStore(service: "com.nothingfancylab.duostore.sources"),
            transport: transport, now: options.clock,
            exchangeRates: ExchangeRates(transport: transport, now: options.clock),
            displayCurrencies: UserDefaultsDisplayCurrencyStore(),
            appRatings: AppRatings(transport: transport, now: options.clock, region: Locale.current.region?.identifier),
            // Only the person's own data is stored; a scripted run keeps everything in memory.
            snapshots: FileSnapshotStore(directory: MCPHost.defaultDirectory()),
            // AdMob's Google sign-in opens in the default browser; a scripted run has no browser.
            browser: BrowserSignIn { url in
                await MainActor.run { _ = NSWorkspace.shared.open(url) }
            },
            playTitles: PlayStoreTitles(transport: transport)
        )
        let preview = Demo.repositories(.empty, now: options.clock()).mcp
        let model = AppModel(ownData: sync.repositories(mcp: preview), clock: options.clock)
        model.connections = sync
        return (model, sync)
    }

    var body: some Scene {
        #if DEBUG
            mainWindow.commands {
                AppCommands(scenarios: scenarios)
                DebugCommands(scenarios: scenarios)
            }
        #else
            mainWindow.commands {
                AppCommands(scenarios: scenarios)
            }
        #endif
        aboutWindow
        menuBarItem
        Settings {
            SettingsView(sync: settingsSync)
                .preferredColorScheme(.dark)
        }
    }

    /// Shown in a normal run, and in a scripted run only with `-showsMenuBar`.
    private var menuBarItem: some Scene {
        MenuBarExtra(isInserted: .constant(options.keepsRunningInMenuBar)) {
            MenuBarPanel(menuBar: menuBar)
        } label: {
            MenuBarLabel(menuBar: menuBar)
        }
        .menuBarExtraStyle(.window)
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
        .defaultLaunchBehavior(.presented)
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
