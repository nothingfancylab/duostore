import AppKit
import SwiftUI

/// Brings the app and its main window forward: when a client asks to sign in over MCP, so the person sees
/// the question at once, and from the menu bar panel. The main window is reopened when it was closed.
@MainActor
enum SignInPresenter {
    /// Opens the main window; set from the environment by `RootView` and the menu bar item.
    private static var openWindow: OpenWindowAction?

    static func remember(_ action: OpenWindowAction) {
        openWindow = action
    }

    /// Shows the main window, reopening it when it was closed, and brings the app forward.
    static func showMainWindow() {
        // Asked for by the person or a client: a login launch must not close this window.
        AppLifecycle.current?.launchedAtLogin = false
        AppLifecycle.willShowMainWindow()
        if let window = SingleKeyGuard.mainWindow {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            // A closed window shown again does not move to a new window, so `RootView` does not report it.
            AppLifecycle.current?.mainWindowDidAppear(window)
        } else {
            openWindow?(id: "main")
        }
        NSApp.activate()
    }

    static func bringForward() {
        showMainWindow()
        // When the system keeps another app in front, the Dock icon asks for attention instead.
        NSApp.requestUserAttention(.informationalRequest)
    }
}
