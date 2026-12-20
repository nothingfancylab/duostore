import XCTest

/// The menu bar item: a normal run (or `-showsMenuBar YES`) keeps Duostore in the menu bar; other
/// scripted runs show no item, so tests and screenshots leave the menu bar alone.
///
/// The status item tests are skipped: on current macOS the accessibility tree lists only the system's own
/// status items (hosted by `MenuBarAgent`). The app's item is there (its status bar window exists), but
/// neither the app nor `MenuBarAgent` exposes it, so `app.statusItems["Duostore"]` never matches. The
/// absence check proves nothing without the presence check, so both are skipped.
@MainActor
extension WalkthroughTests {
    func testMenuBarItemShowsWithTheFlag() throws {
        throw XCTSkip("status items are not reachable from XCUITest")
    }

    func testNoMenuBarItemInScriptedRuns() throws {
        throw XCTSkip("status items are not reachable from XCUITest")
    }

    /// With the menu bar item, closing the main window leaves the app running, without its Dock icon.
    func testClosingTheWindowKeepsRunningWithTheFlag() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow, "-showsMenuBar", "YES"]
        launchOnScreen(app)
        let window = app.windows["Duostore"]
        window.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(window.waitForNonExistence(timeout: 5))
        // Long enough for a quit after the last window closed to have happened.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertEqual(app.state, .runningBackground)
        app.terminate()
    }

    /// Without the menu bar item, a scripted run quits with its window, as before.
    func testClosingTheWindowQuitsInScriptedRuns() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        app.windows["Duostore"].buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 10))
    }
}
