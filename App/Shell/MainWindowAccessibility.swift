import AppKit

/// SwiftUI hosts the main window's content in an AppKit hosting view that the accessibility tree
/// shows as a group with no description. It gets the app's name.
@MainActor
enum MainWindowAccessibility {
    static func describe(_ window: NSWindow) {
        window.contentView?.setAccessibilityLabel("Duostore")
    }
}
