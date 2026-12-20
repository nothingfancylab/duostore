import XCTest

/// The menu bar item: a normal run (or `-showsMenuBar YES`) keeps Duostore in the menu bar; other
/// scripted runs show no item, so tests and screenshots leave the menu bar alone.
///
/// Skipped: on current macOS the accessibility tree lists only the system's own status items (hosted by
/// `MenuBarAgent`). The app's item is there (its status bar window exists), but neither the app nor
/// `MenuBarAgent` exposes it, so `app.statusItems["Duostore"]` never matches. The absence check proves
/// nothing without the presence check, so both are skipped.
@MainActor
extension WalkthroughTests {
    func testMenuBarItemShowsWithTheFlag() throws {
        throw XCTSkip("status items are not reachable from XCUITest")
    }

    func testNoMenuBarItemInScriptedRuns() throws {
        throw XCTSkip("status items are not reachable from XCUITest")
    }
}
