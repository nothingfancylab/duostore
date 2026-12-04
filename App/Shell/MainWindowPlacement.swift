import AppKit
import DuostoreCore

/// Keeps the main window on the display it opens on.
///
/// - In a normal run the restored frame is left alone while the window's title strip can be
///   reached on some display (across two displays or under the Dock is fine). Only a window that
///   cannot be dragged back (saved on a display that is gone, or off every display) is moved onto
///   the nearest one (`WindowGeometry.pulledBack`). A full-screen window is left alone.
/// - In a scripted run (`-scenario` or `-frozenNow`) the saved frame is replaced and not saved
///   again: the window opens at `-windowSize` (or the default size), centred in the visible area.
@MainActor
enum MainWindowPlacement {
    /// The window size when nothing else asks for one.
    static let defaultSize = CGSize(width: 1440, height: 900)

    static func place(_ window: NSWindow, options: LaunchOptions, minimum: CGSize) {
        guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
        let minimum = CGSize(
            width: max(minimum.width, window.minSize.width),
            height: max(minimum.height, window.minSize.height)
        )
        if options.isScripted {
            window.setFrameAutosaveName("")
            let size = fitted(options.windowSize ?? defaultSize, minimum: minimum, in: visible.size)
            window.setFrame(centred(size, in: visible), display: true)
        } else if !window.styleMask.contains(.fullScreen) {
            let screens = NSScreen.screens.map(\.visibleFrame)
            if let frame = WindowGeometry.pulledBack(window.frame, screens: screens) {
                window.setFrame(frame, display: true)
            }
        }
    }

    /// `size`, no larger than the visible area and no smaller than the minimum (the visible area
    /// wins when it is smaller than the minimum).
    nonisolated static func fitted(_ size: CGSize, minimum: CGSize, in visible: CGSize) -> CGSize {
        CGSize(
            width: min(max(size.width, minimum.width), visible.width),
            height: min(max(size.height, minimum.height), visible.height)
        )
    }

    nonisolated static func centred(_ size: CGSize, in visible: CGRect) -> CGRect {
        CGRect(
            x: (visible.midX - size.width / 2).rounded(),
            y: (visible.midY - size.height / 2).rounded(),
            width: size.width,
            height: size.height
        )
    }
}
