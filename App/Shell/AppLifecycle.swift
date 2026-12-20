import AppKit

/// Keeps Duostore running in the menu bar when its window closes, so the MCP server and the sync go on:
/// with the main window open the app has a Dock icon (`.regular`); once it closes, only the menu bar
/// item stays (`.accessory`). A scripted run without `-showsMenuBar` quits with its window, as before.
@MainActor
final class AppLifecycle: NSObject, NSApplicationDelegate {
    /// Set by `DuostoreApp.init` from the launch options, before the app finishes launching.
    static var keepsRunningInMenuBar = true
    /// The running delegate. `NSApp.delegate` is SwiftUI's own object, which forwards to this one.
    private(set) weak static var current: AppLifecycle?
    /// True when the system opened Duostore at login.
    var launchedAtLogin = false

    /// The main window whose closing hides the Dock icon.
    private weak var observedWindow: NSWindow?

    override init() {
        super.init()
        Self.current = self
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool {
        !Self.keepsRunningInMenuBar
    }

    /// Opening Duostore again (Finder, the Dock, Spotlight) while the main window is not showing brings it
    /// back. Decided on the main window itself: Settings, About or the menu bar item may be showing.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        if SingleKeyGuard.mainWindow?.isVisible != true {
            SignInPresenter.showMainWindow()
        }
        return true
    }

    /// Gives the app its Dock icon and menu before it is activated to show the main window: an app made
    /// `.regular` after it is already active can show a Dock icon without its menu.
    static func willShowMainWindow() {
        guard keepsRunningInMenuBar else { return }
        NSApp.setActivationPolicy(.regular)
    }

    /// Called whenever the main window is shown: the Dock icon comes back, and goes again when that window
    /// closes. Safe to call more than once for the same window.
    func mainWindowDidAppear(_ window: NSWindow) {
        guard Self.keepsRunningInMenuBar else { return }
        Self.willShowMainWindow()
        guard window !== observedWindow else { return }
        let center = NotificationCenter.default
        if let observedWindow {
            center.removeObserver(self, name: NSWindow.willCloseNotification, object: observedWindow)
        }
        center.addObserver(
            self, selector: #selector(mainWindowWillClose(_:)), name: NSWindow.willCloseNotification, object: window
        )
        observedWindow = window
    }

    @objc private func mainWindowWillClose(_: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
