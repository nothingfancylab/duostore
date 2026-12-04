import AppKit
import DuostoreFeatures

/// Keeps the single-key menu shortcuts (`1`, `2`, `D`, `⇧A`, `⇧G`, `R`) out of typing, and keeps the
/// palette's keys working while it is open.
///
/// AppKit offers a key-down event to the menu bar before the focused view, so a menu item whose key
/// equivalent has no ⌘ would take a "1" typed into a text field. This local monitor sees the event
/// first and dispatches every single key itself, so the menu never sees one (the menu shows the keys
/// and runs the same `SingleKeyShortcut` when clicked):
/// - when an editable text field or text view has keyboard focus, the palette is open in the key's
///   window, or the key is for any window but the main one (About, a sheet, a popover), the key goes
///   straight to the first responder: it is typing;
/// - otherwise, including selectable but non-editable text (a review body), the shortcut runs if it
///   is enabled (`SingleKeyShortcut.isEnabled`, the menu item's condition too). A disabled one, or a
///   held key's repeats, does nothing. `SingleKeyShortcut.decide` makes the whole decision.
///
/// While the palette is open, Tab never leaves its window, and `esc`, the arrows and Return reach the
/// palette even when its search field has lost focus.
///
/// The monitor is installed once and lives for the app's lifetime. It holds the window's one
/// `AppModel` (the `ScenarioController`'s model, which a scenario change reuses).
@MainActor
enum SingleKeyGuard {
    /// A palette key, for `paletteKeys`.
    enum PaletteKey {
        case escape, moveUp, moveDown, activate
    }

    /// Set by the open palette; handles its keys when the search field does not have focus.
    static var paletteKeys: ((PaletteKey) -> Void)?
    /// The window that hosts the open palette. Its keys and Tab are claimed in that window only.
    weak static var paletteWindow: NSWindow?
    /// The main window, set by `RootView`. Single keys are shortcuts there only; in any other window
    /// (About, a sheet, a popover) they are typing, so they never act on the main window from there.
    weak static var mainWindow: NSWindow?

    private static let tabKeyCode: UInt16 = 48
    private static var monitor: Any?

    static func install(model: AppModel) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            route(event, model: model)
        }
    }

    private static func route(_ event: NSEvent, model: AppModel) -> NSEvent? {
        guard let window = event.window else { return event }
        let responder = window.firstResponder
        let isTyping = isEditableText(responder)
        let isPaletteHere = model.isPalettePresented && paletteWindow === window
        // About, a sheet or a popover: the main window must not navigate from there.
        let isOtherWindow = window !== mainWindow || window.sheetParent != nil || !window.canBecomeMain

        if isPaletteHere {
            if event.keyCode == tabKeyCode {
                return nil
            }
            if !isTyping, let paletteKey = paletteKey(event), let handler = paletteKeys {
                handler(paletteKey)
                return nil
            }
        }

        let state = SingleKeyShortcut.State(model, textHasFocus: isTyping || isPaletteHere || isOtherWindow)
        switch SingleKeyShortcut.decide(
            characters: event.charactersIgnoringModifiers, modifiers: modifiers(event),
            isRepeat: event.isARepeat, state: state
        ) {
        case .pass:
            // Not a shortcut, or one that is off: the window handles the key as usual (the menu item
            // is disabled under the same condition, so it does not run either).
            return event
        case .type:
            // In About, a sheet or a popover with no text field focused there is nothing to type
            // into, and the hosting view would hand the key on to the menu: drop it.
            if isOtherWindow, !isTyping {
                return nil
            }
            // The same path the window would take, minus the menu bar's key equivalents.
            responder?.keyDown(with: event)
            return nil
        case .swallow:
            return nil
        case let .run(shortcut):
            // Performed here rather than left to the menu: some focused views (selectable text) take
            // a key equivalent without a command key before the menu sees it.
            return shortcut.perform(on: model) ? nil : event
        }
    }

    /// The held modifier keys; caps lock is left out on purpose.
    private static func modifiers(_ event: NSEvent) -> SingleKeyShortcut.Modifiers {
        let flags = event.modifierFlags
        var result: SingleKeyShortcut.Modifiers = []
        if flags.contains(.shift) {
            result.insert(.shift)
        }
        if flags.contains(.command) {
            result.insert(.command)
        }
        if flags.contains(.control) {
            result.insert(.control)
        }
        if flags.contains(.option) {
            result.insert(.option)
        }
        return result
    }

    /// A field editor or an editable text view; a selectable read-only text is not.
    private static func isEditableText(_ responder: NSResponder?) -> Bool {
        (responder as? NSText)?.isEditable == true
    }

    private static func paletteKey(_ event: NSEvent) -> PaletteKey? {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        guard flags.isEmpty else { return nil }
        switch event.keyCode {
        case 53: return .escape
        case 126: return .moveUp
        case 125: return .moveDown
        case 36, 76: return .activate
        default: return nil
        }
    }
}
