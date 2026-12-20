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
    /// True when the system opened Duostore at login. Cleared once the main window has been closed for it.
    var launchedAtLogin = false

    /// The main window whose closing hides the Dock icon.
    private weak var observedWindow: NSWindow?

    override init() {
        super.init()
        Self.current = self
    }

    /// The system opens a login item with an open-application event that carries the login-item marker.
    func applicationWillFinishLaunching(_: Notification) {
        guard let event = NSAppleEventManager.shared().currentAppleEvent,
              event.eventID == AEEventID(kAEOpenApplication),
              event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
              == OSType(keyAELaunchedAsLogInItem)
        else { return }
        launchedAtLogin = true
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
        closeForLoginLaunch(window)
    }

    /// A login launch starts in the menu bar alone: the main window, which opens by default, is closed the
    /// first time it appears (closing it also drops the Dock icon). Opening it by hand later keeps it.
    private func closeForLoginLaunch(_ window: NSWindow) {
        guard launchedAtLogin else { return }
        launchedAtLogin = false
        DispatchQueue.main.async { window.close() }
    }

    @objc private func mainWindowWillClose(_: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}
