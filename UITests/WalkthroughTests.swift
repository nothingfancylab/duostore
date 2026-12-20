import XCTest

final class WalkthroughTests: XCTestCase {
    let frozenNow = "2026-12-01T10:00:00Z"

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testShellNavigates() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["pill.sampleData"].waitForExistence(timeout: 5))

        let badge = elements["sidebar.reviews.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertEqual(badge.label, "12")

        elements["sidebar.sources"].click()
        XCTAssertTrue(elements["screen.sources"].waitForExistence(timeout: 5))

        let firstPinned = elements
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "sidebar.app."))
            .firstMatch
        XCTAssertTrue(firstPinned.waitForExistence(timeout: 5))
        firstPinned.click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 5))

        app.terminate()
        app.launchArguments = ["-scenario", "empty", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let emptyElements = app.descendants(matching: .any)
        // Wait for the loaded empty state, so the checks below do not pass on the loading state.
        let emptyLine = emptyElements["sidebar.pinned.empty"]
        XCTAssertTrue(emptyLine.waitForExistence(timeout: 5))
        XCTAssertEqual(
            emptyLine.value as? String,
            "Your apps appear here after you connect App Store Connect or Google Play."
        )
        XCTAssertTrue(emptyElements["screen.overview"].exists)
        XCTAssertFalse(emptyElements["sidebar.reviews.badge"].exists)

        let storeFilter = emptyElements["topbar.store"]
        XCTAssertTrue(storeFilter.exists)
        let appStoreOption = storeFilter.buttons
            .matching(NSPredicate(format: "label == %@", "App Store"))
            .firstMatch
        XCTAssertTrue(appStoreOption.exists)
        XCTAssertFalse(appStoreOption.isEnabled)
    }

    @MainActor
    func testOverviewShowsData() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["overview.normal"].waitForExistence(timeout: 10))
        for tile in ["revenue", "subscribers", "downloads", "rating"] {
            XCTAssertTrue(elements["overview.kpi.\(tile)"].exists, "missing KPI tile \(tile)")
        }

        // Plumeroot is the first pinned demo app.
        let pulseRow = elements["overview.pulse.plumeroot"]
        XCTAssertTrue(pulseRow.waitForExistence(timeout: 5))
        pulseRow.click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 5))

        elements["sidebar.overview"].click()
        XCTAssertTrue(elements["overview.normal"].waitForExistence(timeout: 10))

        let reply = elements["overview.waiting.reply.0"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        reveal(reply, in: app)
        reply.click()
        let field = elements["reply.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText("Thanks for the report.")
        let send = elements["reply.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        reveal(send, in: app)
        send.click()
        let composer = elements["reply.composer"]
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: composer)
        wait(for: [gone], timeout: 10)
        // The reply reached the repository: the sidebar count of reviews waiting drops by one.
        let badge = elements["sidebar.reviews.badge"]
        let dropped = expectation(for: NSPredicate(format: "label == %@", "11"), evaluatedWith: badge)
        wait(for: [dropped], timeout: 10)

        app.terminate()
        app.launchArguments = ["-scenario", "empty", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.descendants(matching: .any)["overview.empty"].waitForExistence(timeout: 10))

        app.terminate()
        app.launchArguments = ["-scenario", "firstSync", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.descendants(matching: .any)["overview.firstSync"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testReviewsReply() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        let sidebarReviews = elements["sidebar.reviews"]
        XCTAssertTrue(sidebarReviews.waitForExistence(timeout: 10))
        sidebarReviews.click()
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 10))

        let subtitle = elements["reviews.subtitle"]
        XCTAssertTrue(subtitle.waitForExistence(timeout: 10))
        // SwiftUI exposes a Text's string as its value; accept it there or in the label.
        let subtitleIs = "label == %@ OR value == %@"
        let twelve = expectation(
            for: NSPredicate(format: subtitleIs, "12 need a reply · All platforms", "12 need a reply · All platforms"),
            evaluatedWith: subtitle
        )
        wait(for: [twelve], timeout: 5)
        let badge = elements["sidebar.reviews.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 5))
        XCTAssertEqual(badge.label, "12")

        replyToFirstReview(elements, text: "Thanks, a fix is on the way.")

        let eleven = expectation(
            for: NSPredicate(format: subtitleIs, "11 need a reply · All platforms", "11 need a reply · All platforms"),
            evaluatedWith: subtitle
        )
        let badgeEleven = expectation(for: NSPredicate(format: "label == %@", "11"), evaluatedWith: badge)
        wait(for: [eleven, badgeEleven], timeout: 10)

        let allChip = elements["reviews.view.all"]
        XCTAssertTrue(allChip.waitForExistence(timeout: 5))
        allChip.click()
        // Only the All view lists answered reviews: its newest card is the one just replied to.
        let firstAction = elements["reviews.card.0.reply"]
        let answered = expectation(
            for: NSPredicate(format: "label BEGINSWITH %@", "Edit reply"),
            evaluatedWith: firstAction
        )
        wait(for: [answered], timeout: 10)

        app.terminate()
        app.launchArguments = ["-scenario", "empty", "-frozenNow", frozenNow]
        launchOnScreen(app)
        let emptyElements = app.descendants(matching: .any)
        let emptySidebarReviews = emptyElements["sidebar.reviews"]
        XCTAssertTrue(emptySidebarReviews.waitForExistence(timeout: 10))
        emptySidebarReviews.click()
        XCTAssertTrue(emptyElements["reviews.empty"].waitForExistence(timeout: 10))
    }

    @MainActor
    func testProductDetail() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        // Plumeroot is the first pinned demo app.
        let pinned = elements["sidebar.app.plumeroot"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 10))
        pinned.click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 10))
        for part in ["header", "funnel", "health", "traffic", "countries", "reviews"] {
            XCTAssertTrue(elements["product.\(part)"].waitForExistence(timeout: 5), "missing \(part)")
        }

        let openReviews = elements["product.openReviews"]
        XCTAssertTrue(openReviews.waitForExistence(timeout: 5))
        reveal(openReviews, in: app)
        openReviews.click()
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 10))
        let chip = elements["reviews.app.plumeroot"]
        XCTAssertTrue(chip.waitForExistence(timeout: 10))
        // SwiftUI exposes the selected trait as isSelected or as the value 1; accept either.
        let selected = expectation(
            for: NSPredicate(format: "isSelected == true OR value == 1 OR value == %@", "1"),
            evaluatedWith: chip
        )
        wait(for: [selected], timeout: 5)
    }

    @MainActor
    func testProductScale() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "stress", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        // In stress, Plumeroot (the first pinned app) has 14 sources and 14 countries.
        let pinned = elements["sidebar.app.plumeroot"]
        XCTAssertTrue(pinned.waitForExistence(timeout: 10))
        pinned.click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 10))

        for table in ["traffic", "countries"] {
            let toggle = elements["product.\(table).toggle"]
            XCTAssertTrue(toggle.waitForExistence(timeout: 10), "missing \(table) toggle")
            XCTAssertTrue(elements["product.\(table).row.7"].exists, "\(table) shows eight rows")
            let ninth = elements["product.\(table).row.8"]
            XCTAssertFalse(ninth.exists, "\(table) starts with eight rows")

            reveal(toggle, in: app)
            toggle.click()
            XCTAssertTrue(ninth.waitForExistence(timeout: 5), "\(table) shows all rows")

            reveal(toggle, in: app)
            toggle.click()
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: ninth)
            wait(for: [gone], timeout: 5)
        }
    }

    /// Scrolls the screen until `element`, top to bottom, is inside the visible part of its scroll view
    /// (macOS does not scroll for a click). `isHittable` alone is not enough: it is already true
    /// while the element straddles the window's bottom edge, and the click at its centre then lands
    /// outside the window.
    @MainActor
    func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        let scrollView = app.scrollViews.containing(.any, identifier: element.identifier).firstMatch
        func isRevealed() -> Bool {
            guard element.isHittable else { return false }
            let frame = element.frame
            let visible = scrollView.frame
            return frame.minY >= visible.minY - 0.5 && frame.maxY <= visible.maxY + 0.5
        }
        var tries = 0
        while !isRevealed(), tries < 30 {
            // Up when the element is above the visible part, otherwise down (also while it does not exist yet).
            let isAbove = element.exists && element.frame.minY < scrollView.frame.minY
            scrollView.scroll(byDeltaX: 0, deltaY: isAbove ? 200 : -200)
            tries += 1
        }
        if !isRevealed() {
            // Too far: come back up.
            tries = 0
            while !isRevealed(), tries < 30 {
                scrollView.scroll(byDeltaX: 0, deltaY: 200)
                tries += 1
            }
        }
    }

    /// Opens the composer on the first review card, types `text` and sends it.
    @MainActor
    func replyToFirstReview(_ elements: XCUIElementQuery, text: String) {
        let reply = elements["reviews.card.0.reply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        reply.click()
        let field = elements["reply.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.click()
        field.typeText(text)
        let send = elements["reply.send"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        send.click()
    }
}

@MainActor
extension WalkthroughTests {
    func testSourcesAndMCP() {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-frozenNow", frozenNow]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        let sidebarSources = elements["sidebar.sources"]
        XCTAssertTrue(sidebarSources.waitForExistence(timeout: 10))
        sidebarSources.click()
        XCTAssertTrue(elements["screen.sources"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["sources.keychainNote"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["sources.row.appStoreConnect"].waitForExistence(timeout: 5))

        elements["sidebar.mcp"].click()
        XCTAssertTrue(elements["screen.mcp"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["mcp.banner"].waitForExistence(timeout: 5))
        checkServerPreview(elements)

        checkWritingToolConfirmation(app, elements)

        // Stress: a source used by many apps shows four chips, then "+N more".
        app.terminate()
        app.launchArguments = ["-scenario", "stress", "-frozenNow", frozenNow]
        launchOnScreen(app)
        let stressElements = app.descendants(matching: .any)
        let stressSources = stressElements["sidebar.sources"]
        XCTAssertTrue(stressSources.waitForExistence(timeout: 10))
        stressSources.click()
        XCTAssertTrue(stressElements["sources.row.appStoreConnect.more"].waitForExistence(timeout: 10))

        app.terminate()
        app.launchArguments = ["-scenario", "empty", "-frozenNow", frozenNow]
        launchOnScreen(app)
        let emptyElements = app.descendants(matching: .any)
        let emptySources = emptyElements["sidebar.sources"]
        XCTAssertTrue(emptySources.waitForExistence(timeout: 10))
        emptySources.click()
        XCTAssertTrue(emptyElements["sources.empty"].waitForExistence(timeout: 10))
    }

    /// The preview cannot turn the server on: the state reads off, "Turn on" and "Copy address" are
    /// disabled, the reason is shown, and the address card speaks in the future tense.
    private func checkServerPreview(_ elements: XCUIElementQuery) {
        // SwiftUI exposes a Text's string as its value; accept it there or in the label.
        let textIs = "label == %@ OR value == %@"
        let state = elements["mcp.server.state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        let serverOff = expectation(
            for: NSPredicate(format: textIs, "MCP server is off", "MCP server is off"),
            evaluatedWith: state
        )
        wait(for: [serverOff], timeout: 5)
        // The preview cannot turn the server on: "Turn on" and "Copy address" are off, with the hint.
        let toggle = elements["mcp.server.toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(toggle.isEnabled, "Turn on is disabled in the preview")
        XCTAssertFalse(elements["mcp.server.copy"].isEnabled, "Copy address is disabled in the preview")
        let reason = "The MCP server does not run in this preview, so it cannot be turned on."
        let previewNote = elements["mcp.server.previewNote"]
        XCTAssertTrue(previewNote.waitForExistence(timeout: 5), "Turn on explains why it is off")
        XCTAssertTrue(previewNote.label == reason || (previewNote.value as? String) == reason)
        let reachability = elements.matching(NSPredicate(
            format: textIs, "Will be reachable from this Mac only, while Duostore is open or in the menu bar.",
            "Will be reachable from this Mac only, while Duostore is open or in the menu bar."
        )).firstMatch
        XCTAssertTrue(reachability.exists, "the address card speaks in the future tense")
    }

    /// Cancelling the confirmation leaves `reply_to_review` off; "Turn on" switches it on.
    private func checkWritingToolConfirmation(_ app: XCUIApplication, _ elements: XCUIElementQuery) {
        let replySwitch = elements["mcp.tool.reply_to_review"]
        XCTAssertTrue(replySwitch.waitForExistence(timeout: 5))
        replySwitch.click()
        let alert = app.sheets.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        let title = alert.staticTexts
            .matching(NSPredicate(
                format: "label == %@ OR value == %@", "Let agents send replies?", "Let agents send replies?"
            ))
            .firstMatch
        XCTAssertTrue(title.exists)
        // The switch shows the model: off until confirmed.
        XCTAssertEqual(replySwitch.value as? Int, 0)
        alert.buttons["Cancel"].click()
        let dismissed = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: alert)
        wait(for: [dismissed], timeout: 5)
        let switchedOff = expectation(for: NSPredicate(format: "value == 0"), evaluatedWith: replySwitch)
        wait(for: [switchedOff], timeout: 5)

        replySwitch.click()
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Turn on"].click()
        let switchedOn = expectation(for: NSPredicate(format: "value == 1"), evaluatedWith: replySwitch)
        wait(for: [switchedOn], timeout: 5)
    }
}
