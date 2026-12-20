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

    /// Opening Duostore again (Finder, the Dock, Spotlight) while no window shows brings the main window back.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            SignInPresenter.showMainWindow()
        }
        return true
    }

    /// Called whenever the main window is shown: the Dock icon comes back, and goes again when that window
    /// closes. Safe to call more than once for the same window.
    func mainWindowDidAppear(_ window: NSWindow) {
        guard Self.keepsRunningInMenuBar else { return }
        NSApp.setActivationPolicy(.regular)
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
