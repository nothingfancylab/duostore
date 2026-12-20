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
    /// True from a login launch until the main window that opens by default has been closed for it.
    /// Cleared by any explicit show (`SignInPresenter.showMainWindow()`).
    var launchedAtLogin = false

    /// The main window whose closing hides the Dock icon.
    private weak var observedWindow: NSWindow?

    override init() {
        super.init()
        Self.current = self
    }

    /// A launch at login starts in the menu bar alone. The open-application event is read here, not in
    /// `applicationWillFinishLaunching`, where it has not been dispatched yet. Under SwiftUI the main
    /// window may already be showing; otherwise `mainWindowDidAppear` closes it when it appears.
    func applicationDidFinishLaunching(_: Notification) {
        guard Self.keepsRunningInMenuBar, Self.isLoginLaunch() else { return }
        NSApp.setActivationPolicy(.accessory)
        if let window = SingleKeyGuard.mainWindow {
            DispatchQueue.main.async { window.close() }
        } else {
            launchedAtLogin = true
        }
    }

    /// The system opens a login item with an open-application event that carries the login-item marker.
    private static func isLoginLaunch() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.eventClass == AEEventClass(kCoreEventClass)
            && event.eventID == AEEventID(kAEOpenApplication)
            && event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue
            == OSType(keyAELaunchedAsLogInItem)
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
    /// closes. Safe to call more than once for the same window. After a login launch the window is closed
    /// instead, and the app stays `.accessory`, so neither the window nor the Dock icon flashes.
    func mainWindowDidAppear(_ window: NSWindow) {
        guard Self.keepsRunningInMenuBar else { return }
        observe(window)
        if launchedAtLogin {
            launchedAtLogin = false
            DispatchQueue.main.async { window.close() }
        } else {
            Self.willShowMainWindow()
        }
    }

    private func observe(_ window: NSWindow) {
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
