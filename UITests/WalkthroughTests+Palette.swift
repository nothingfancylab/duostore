import XCTest

/// Task 11: the command palette and the window shortcuts.
extension WalkthroughTests {
    private var paletteFrozenNow: String {
        "2026-12-01T10:00:00Z"
    }

    @MainActor
    func testPaletteOpensApp() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", paletteFrozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["screen.overview"].waitForExistence(timeout: 10))

        let search = openPalette(app, elements)
        search.typeText("fern")
        let first = elements["palette.row.0"]
        let oddfern = expectation(for: NSPredicate(format: "label BEGINSWITH %@", "Oddfern"), evaluatedWith: first)
        wait(for: [oddfern], timeout: 5)
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 5))
        XCTAssertFalse(elements["palette"].exists)

        let again = openPalette(app, elements)
        // Opening again starts from an empty query.
        XCTAssertTrue(elements["palette.row.0"].waitForExistence(timeout: 5))
        again.typeText("zzzz")
        XCTAssertTrue(elements["palette.empty"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: elements["palette"])
        wait(for: [gone], timeout: 5)
    }

    @MainActor
    func testShortcutsDoNotStealTyping() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", paletteFrozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["screen.overview"].waitForExistence(timeout: 10))

        app.typeKey("2", modifierFlags: [])
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 5))

        let reply = elements["reviews.card.0.reply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
        reply.click()
        let field = elements["reply.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        // "1", "2" and "d" are window shortcuts; typed into the composer they are text.
        field.typeText("12 days")
        let typed = expectation(for: NSPredicate(format: "value CONTAINS %@", "12 days"), evaluatedWith: field)
        wait(for: [typed], timeout: 5)
        XCTAssertTrue(elements["screen.reviews"].exists)
        XCTAssertFalse(elements["screen.overview"].exists)

        elements["reply.cancel"].click()
        let closed = expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: elements["reply.composer"]
        )
        wait(for: [closed], timeout: 5)

        app.typeKey("1", modifierFlags: [])
        XCTAssertTrue(elements["screen.overview"].waitForExistence(timeout: 5))
        app.typeKey("m", modifierFlags: [.command, .shift])
        XCTAssertTrue(elements["screen.mcp"].waitForExistence(timeout: 5))
    }

    /// Presses ⌘K and waits until the search field has keyboard focus.
    @MainActor
    func openPalette(_ app: XCUIApplication, _ elements: XCUIElementQuery) -> XCUIElement {
        app.typeKey("k", modifierFlags: .command)
        let search = elements["palette.search"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        let focused = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: search)
        wait(for: [focused], timeout: 5)
        return search
    }
}
