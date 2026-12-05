import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Every window shortcut, in the menu bar. Each shortcut has exactly one owner, here, except `⌘↵`
/// (the reply composer's Send) and `esc` (the palette closes itself; sheets use the system default).
/// The system keeps its own Window menu, including Minimize `⌘M`.
///
/// The single-key shortcuts (`1`, `2`, `D`, `⇧A`, `⇧G`, `R`) are menu key equivalents too, so the menu
/// shows them; `SingleKeyGuard` hands those keys to an editable text field before the menu sees them.
struct AppCommands: Commands {
    let scenarios: ScenarioController
    @Environment(\.openWindow) private var openWindow

    private var model: AppModel {
        scenarios.model
    }

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Duostore") {
                openWindow(id: AboutView.windowID)
            }
        }

        CommandGroup(replacing: .newItem) {
            Button("Connect platform…") {
                model.isPalettePresented = false
                model.isConnectSheetPresented = true
            }
            .keyboardShortcut("n", modifiers: .command)
            .disabled(isBlocked)

            Button("Refresh all sources") {
                model.refreshInBackground()
            }
            .keyboardShortcut("r", modifiers: .command)
            .disabled(isBlocked || !model.filtersEnabled || model.isRefreshing)

            Button("Show My Data") {
                model.isPalettePresented = false
                scenarios.useOwnData()
            }
            .disabled(isBlocked || !model.canShowOwnData)

            Divider()
            item(.replyToFirstReview, "Reply to first review")
        }

        CommandGroup(before: .toolbar) {
            item(.appStoreOnly, "Show App Store only")
            item(.googlePlayOnly, "Show Google Play only")
            Button("Show all platforms") { model.applyStoreFilter(.all) }
                .disabled(isBlocked || !model.filtersEnabled)
            item(.cycleRange, "Change time range")
            Divider()
        }

        CommandMenu("Go") {
            item(.overview, "Overview")
            item(.reviews, "All reviews")
            Button("Sources") { go(.sources) }
                .disabled(isBlocked)
            Button("MCP settings") { go(.mcp) }
                .keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(isBlocked)
            Divider()
            Button(model.isPalettePresented ? "Close command palette" : "Command palette…") {
                model.isPalettePresented.toggle()
            }
            .keyboardShortcut("k", modifiers: .command)
            .disabled(isBlocked)
        }
    }

    /// A menu item for a single-key shortcut. The menu shows the key; `SingleKeyGuard` dispatches it.
    /// Item and key share one condition, `SingleKeyShortcut.isEnabled(in:)`.
    private func item(_ shortcut: SingleKeyShortcut, _ title: String) -> some View {
        Button(title) { shortcut.perform(on: model) }
            .keyboardShortcut(
                KeyEquivalent(shortcut.character), modifiers: shortcut.needsShift ? .shift : []
            )
            .disabled(!shortcut.isEnabled(in: SingleKeyShortcut.State(model)))
    }

    /// True while the connect sheet or a sign-in request is up: the window behind it does not navigate.
    private var isBlocked: Bool {
        model.isConnectSheetPresented || model.signInRequest != nil
    }

    private func go(_ route: Route) {
        model.isPalettePresented = false
        model.route = route
    }
}
