import AppKit
import SwiftUI

/// Brings the app and its main window forward when a client asks to sign in over MCP, so the person sees
/// the question at once. The main window is reopened when it was closed.
@MainActor
enum SignInPresenter {
    /// Opens the main window; set by `RootView` from its environment.
    private static var openWindow: OpenWindowAction?

    static func remember(_ action: OpenWindowAction) {
        openWindow = action
    }

    static func bringForward() {
        if let window = SingleKeyGuard.mainWindow {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow?(id: "main")
        }
        NSApp.activate()
        // When the system keeps another app in front, the Dock icon asks for attention instead.
        NSApp.requestUserAttention(.informationalRequest)
    }
}
