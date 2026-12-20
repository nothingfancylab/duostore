import DuostoreFeatures
import SwiftUI

/// The main window: fixed sidebar, then the top bar over the current screen.
/// Content runs under the hidden title bar; the traffic lights sit over the sidebar.
struct RootView: View {
    /// The window's minimum size, title bar strip included.
    static let minimumSize = CGSize(width: 1100, height: 720)

    let scenarios: ScenarioController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = scenarios.model
        // Read here, so the sheet follows every change of the request or of the sheets that hold it back.
        let signIn = model.visibleSignInRequest
        HStack(spacing: 0) {
            Sidebar(model: model)
            VStack(spacing: 0) {
                TopBar(model: model)
                RouteHost(model: model, scenarios: scenarios)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    // Here rather than on the MCP screen, so nothing behind it can take it down.
                    .sheet(item: Binding(get: { signIn }, set: { _ in })) { request in
                        SignInSheet(request: request, model: model)
                    }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Theme.Color.window)
        // While the palette is open the content behind it is out of reach of VoiceOver; the backdrop
        // takes clicks and the search field keeps Tab.
        .accessibilityHidden(model.isPalettePresented)
        // The mock-up draws the content at 35% under the palette's backdrop.
        .opacity(model.isPalettePresented ? 0.35 : 1)
        .overlay {
            if model.isPalettePresented {
                PaletteView(model: model)
            }
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .ignoresSafeArea(.container, edges: .top)
        .background(HostWindowReader { window in
            SingleKeyGuard.mainWindow = window
            guard let window else { return }
            AppLifecycle.current?.mainWindowDidAppear(window)
            // After SwiftUI has applied its own frame.
            DispatchQueue.main.async {
                MainWindowPlacement.place(window, options: .current, minimum: Self.minimumSize)
                MainWindowAccessibility.describe(window)
            }
        })
        .onAppear {
            SingleKeyGuard.install(model: model)
            // Kept for a sign-in request that arrives after this window was closed.
            SignInPresenter.remember(openWindow)
        }
        .sheet(isPresented: $model.isConnectSheetPresented) {
            ConnectSheet(scenarios: scenarios)
        }
        .task {
            await model.reload()
        }
    }
}
