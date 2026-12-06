import AppKit
import XCTest

/// The walkthrough that produces the README screenshots, the stress data at the minimum
/// window size, a reply sent with the keyboard only, and the accessibility audit.
extension WalkthroughTests {
    /// The README screenshots are taken at this window size, or the largest the display allows
    /// (the app keeps the window inside the display's visible area).
    private var screenshotWindowSize: CGSize {
        CGSize(width: 1440, height: 850)
    }

    /// The smallest window the app allows: 1100 × 720 of content (`RootView.minimumSize`) plus the
    /// 32 pt title-bar strip that the hidden title bar keeps above it.
    private var minimumWindowSize: CGSize {
        CGSize(width: 1100, height: 752)
    }

    /// The palette query in the README screenshot: it finds apps, a review and actions.
    private var paletteQuery: String {
        "pl"
    }

    // MARK: Walkthrough and screenshots

    /// Visits every screen in `sample` and attaches a screenshot of the window for each. The README
    /// images in `docs/screenshots/` are exported from these attachments, from a local run with
    /// `DUOSTORE_SCREENSHOTS=1` (see CONTRIBUTING). Without it the test runs at whatever size fits,
    /// such as on the CI runner's 1024 × 768 display, and still attaches its images.
    @MainActor
    func testWalkthroughSample() {
        // A state folder makes the MCP server real, so its screenshot shows what the app does.
        let app = launchScenario(
            "sample", windowSize: screenshotWindowSize, mcpState: "mcp-ui-test-\(UUID().uuidString)"
        )
        let window = app.windows["Duostore"]
        if ProcessInfo.processInfo.environment["DUOSTORE_SCREENSHOTS"] == "1" {
            let frame = window.frame
            XCTAssertTrue(
                abs(frame.width - screenshotWindowSize.width) < 1 && abs(frame.height - screenshotWindowSize.height) <
                    1,
                "README screenshots need a 1440 × 850 window; this display gives \(Int(frame.width)) × "
                    + "\(Int(frame.height)). Use a display whose visible area is at least 1440 × 850."
            )
        }
        // The size the screenshots were taken at.
        let size = XCTAttachment(string: "\(Int(window.frame.width)) × \(Int(window.frame.height))")
        size.name = "window-size"
        size.lifetime = .keepAlways
        add(size)
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["pill.sampleData"].waitForExistence(timeout: 10))

        XCTAssertTrue(elements["overview.normal"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["screen.overview"].exists)
        attachScreenshot(of: window, named: "overview", when: elements["overview.pulse.plumeroot"], in: app)

        elements["sidebar.reviews"].click()
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["reviews.card.0"].waitForExistence(timeout: 10))
        attachScreenshot(of: window, named: "reviews", when: elements["reviews.card.0.reply"], in: app)

        // Plumeroot is the first pinned demo app.
        elements["sidebar.app.plumeroot"].click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["product.funnel"].waitForExistence(timeout: 10))
        attachScreenshot(of: window, named: "product", when: elements["product.title"], in: app)

        elements["sidebar.sources"].click()
        XCTAssertTrue(elements["screen.sources"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["sources.row.appStoreConnect"].waitForExistence(timeout: 10))
        attachScreenshot(of: window, named: "sources", when: elements["sources.row.appStoreConnect.status"], in: app)

        elements["sidebar.mcp"].click()
        XCTAssertTrue(elements["screen.mcp"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["mcp.server.state"].waitForExistence(timeout: 10))
        elements["mcp.server.toggle"].click()
        let isOn = NSPredicate(format: "label == %@ OR value == %@", "MCP server is on", "MCP server is on")
        wait(for: [expectation(for: isOn, evaluatedWith: elements["mcp.server.state"])], timeout: 10)
        attachScreenshot(of: window, named: "mcp", when: elements["mcp.server.state"], in: app)
        elements["mcp.server.toggle"].click()

        elements["sidebar.overview"].click()
        XCTAssertTrue(elements["overview.normal"].waitForExistence(timeout: 10))
        let search = openPalette(app, elements)
        search.typeText(paletteQuery)
        XCTAssertTrue(elements["palette.row.0"].waitForExistence(timeout: 5))
        attachScreenshot(of: window, named: "palette", when: elements["palette.row.0"], in: app)
        app.typeKey(.escape, modifierFlags: [])
    }

    // MARK: Stress at the minimum size

    /// Review Focus 5: 30 apps, 1,042 reviews, an 80-character app name and a 4,000-character review
    /// at the smallest window the app allows. Nothing runs past its container, the sync button stays
    /// clickable, and the long review's Reply is reachable by scrolling.
    @MainActor
    func testStressAtMinimumSize() {
        // Ask for less than the minimum: the window opens at the minimum.
        let app = launchScenario("stress", windowSize: CGSize(width: 600, height: 400))
        let window = app.windows["Duostore"]
        assertMinimumSize(window.frame)
        // The window fits on the display: drag its bottom-right corner inwards, which cannot make it
        // smaller. On a display smaller than the minimum window (the CI runner's 1024 × 768) that
        // corner is off the display, so there is nothing to drag.
        let fits = displayFits(window.frame.size, window: window.frame)
        if fits {
            let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
                .withOffset(CGVector(dx: -2, dy: -2))
            corner.press(forDuration: 0.2, thenDragTo: corner.withOffset(CGVector(dx: -200, dy: -150)))
            assertMinimumSize(window.frame)
            XCTAssertGreaterThanOrEqual(window.frame.minX, 0, "window on the display after the drag")
        }

        let elements = app.descendants(matching: .any)
        let sync = elements["topbar.sync"]

        // Overview: the long name's sidebar row and pulse row.
        XCTAssertTrue(elements["overview.normal"].waitForExistence(timeout: 10))
        let longRow = elements["sidebar.app.long-name"]
        XCTAssertTrue(longRow.waitForExistence(timeout: 10))
        assertHorizontallyInside(longRow, elements["sidebar"], "sidebar row")
        assertHorizontallyInside(elements["overview.pulse.long-name"], elements["overview.pulse"], "pulse row")
        assertReachable(sync, in: window, fits: fits, "sync on Overview")

        // Product: the header title truncates inside the header.
        longRow.click()
        XCTAssertTrue(elements["screen.product"].waitForExistence(timeout: 10))
        let title = elements["product.title"]
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        assertHorizontallyInside(title, elements["product.header"], "product title")
        assertHorizontallyInside(elements["product.header"], elements["screen.product"], "product header")
        assertReachable(sync, in: window, fits: fits, "sync on Product")

        // Reviews: the 4,000-character review, expanded, still has a reachable Reply.
        elements["sidebar.reviews"].click()
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 10))
        XCTAssertTrue(elements["reviews.card.0"].waitForExistence(timeout: 10))
        guard let card = longReviewCard(in: app) else {
            XCTFail("the 4,000-character review is not in the list")
            return
        }
        let id = card.identifier
        assertHorizontallyInside(card, elements["screen.reviews"], "long review card")
        let more = elements["\(id).more"]
        XCTAssertTrue(more.exists, "the long review starts collapsed")
        reveal(more, in: app)
        more.click()
        let reply = elements["\(id).reply"]
        reveal(reply, in: app)
        XCTAssertTrue(reply.isHittable, "Reply on the long review")
        assertReachable(sync, in: window, fits: fits, "sync on Reviews")
    }

    // MARK: Keyboard only

    /// `2` opens All reviews, `R` opens the composer on the first review with the text focused, and
    /// `⌘↵` sends. No Tab: Tab reaches buttons only with the system's Keyboard navigation setting on.
    @MainActor
    func testKeyboardOnly() {
        let app = launchScenario("sample")
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["screen.overview"].waitForExistence(timeout: 10))
        let badge = elements["sidebar.reviews.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 10))
        XCTAssertEqual(badge.label, "12")

        app.typeKey("2", modifierFlags: [])
        XCTAssertTrue(elements["screen.reviews"].waitForExistence(timeout: 5))
        XCTAssertTrue(elements["reviews.card.0.reply"].waitForExistence(timeout: 10))

        app.typeKey("r", modifierFlags: [])
        let field = elements["reply.text"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        let focused = expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)
        wait(for: [focused], timeout: 5)
        // "2", "d" and "r" are shortcuts elsewhere; here they are text.
        app.typeText("Thanks, a fix for 2.4 is ready.")
        let typed = expectation(
            for: NSPredicate(format: "value CONTAINS %@", "a fix for 2.4"), evaluatedWith: field
        )
        wait(for: [typed], timeout: 5)
        app.typeKey(.return, modifierFlags: .command)

        let eleven = expectation(for: NSPredicate(format: "label == %@", "11"), evaluatedWith: badge)
        wait(for: [eleven], timeout: 10)
    }

    // MARK: Accessibility audit

    /// The system audit on every screen in `sample`: every issue on every screen is collected, and
    /// the test fails once with the whole list. An issue on an element that every screen shows (the
    /// sidebar, the window) is listed once, under the first screen.
    ///
    /// Every audit type runs, except one case: when the display is smaller than the window (the CI
    /// runner's 1024 × 768 against the 1100 × 752 minimum) the contrast check is skipped. There it
    /// measures text cut off by the display's edge and reports pills with 11.7:1 text, so its
    /// results are not reliable. `ContrastTests` checks the colour pairs instead. A few contrast
    /// findings are not counted either: see `isUncounted`.
    @MainActor
    func testAccessibilityAudit() throws {
        // Off. The fallback if the MCP switches still report "Parent/Child mismatch" without an
        // element after their fix: on, those (and only those, on MCP) are not listed.
        let excludesElementlessParentChildOnMCP = false
        let app = launchScenario("sample", windowSize: screenshotWindowSize)
        let window = app.windows["Duostore"]
        var types = XCUIAccessibilityAuditType.all
        var skipNote = ""
        if !displayFits(window.frame.size, window: window.frame) {
            types.remove(.contrast)
            let note = "Contrast audit skipped: the display (\(display(of: window.frame).map { "\($0.frame.size)" } ?? "?")) "
                + "is smaller than the window (\(window.frame.size)), so text is cut off at its edge."
            print(note)
            skipNote = "\n" + note
            let attachment = XCTAttachment(string: note)
            attachment.name = "contrast-skipped"
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        let elements = app.descendants(matching: .any)
        let screens: [(sidebar: String?, ready: String)] = [
            (nil, "overview.normal"),
            ("sidebar.reviews", "reviews.card.0"),
            ("sidebar.app.plumeroot", "product.funnel"),
            ("sidebar.sources", "sources.row.appStoreConnect"),
            ("sidebar.mcp", "mcp.server.state")
        ]
        var issues: [String] = []
        var seen: Set<String> = []
        for screen in screens {
            if let sidebar = screen.sidebar {
                elements[sidebar].click()
            }
            XCTAssertTrue(elements[screen.ready].waitForExistence(timeout: 10), screen.ready)
            try app.performAccessibilityAudit(for: types) { issue in
                if Self.isUncounted(issue, screen: screen.ready, window: window.frame) {
                    return true
                }
                let elementlessParentChildOnMCP = screen.ready == "mcp.server.state"
                    && issue.auditType == .parentChild && issue.element == nil
                if excludesElementlessParentChildOnMCP, elementlessParentChildOnMCP {
                    return true
                }
                let line = Self.describe(issue)
                // Issues without an element cannot be told apart: keep each one.
                if issue.element == nil || seen.insert(line).inserted {
                    issues.append("[\(screen.ready)] \(line)")
                }
                // Recorded here; the test fails below with every issue from every screen.
                return true
            }
        }
        if !issues.isEmpty {
            XCTFail("\(issues.count) accessibility issue(s):\n" + issues.joined(separator: "\n") + skipNote)
        }
    }

    /// One line per issue: the audit type, what is wrong (in full) and which element.
    @MainActor
    private static func describe(_ issue: XCUIAccessibilityAuditIssue) -> String {
        var line = "type \(issue.auditType.rawValue): \(issue.compactDescription) (\(issue.detailedDescription))"
        if let element = issue.element {
            let frame = element.frame
            line += " — element type \(element.elementType.rawValue), id \"\(element.identifier)\", "
                + "label \"\(element.label)\", frame \(Int(frame.minX)),\(Int(frame.minY)) "
                + "\(Int(frame.width))×\(Int(frame.height))"
        } else {
            line += " — no element"
        }
        return line
    }

    // MARK: Helpers

    /// Launches `scenario` with the main window at `windowSize` (`-windowSize`: the app keeps it
    /// inside the display's visible area and no smaller than its minimum).
    @MainActor
    private func launchScenario(
        _ scenario: String, windowSize: CGSize? = nil, mcpState: String? = nil
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", scenario, "-frozenNow", frozenNow]
        if let windowSize {
            app.launchArguments += ["-windowSize", "\(Int(windowSize.width))x\(Int(windowSize.height))"]
        }
        if let mcpState {
            app.launchArguments += ["-mcpStateDirectory", mcpState]
        }
        launchOnScreen(app)
        return app
    }

    /// Attaches a screenshot of the window once `ready` (a leaf element of the screen: a row, a
    /// title, a button) exists and has stopped moving, and nothing is loading: no progress
    /// indicator (the sync spinner, "load more") is left.
    @MainActor
    private func attachScreenshot(
        of window: XCUIElement, named name: String, when ready: XCUIElement, in app: XCUIApplication
    ) {
        XCTAssertTrue(ready.waitForExistence(timeout: 10), "\(name): \(ready.identifier)")
        var frame = ready.frame
        for _ in 0 ..< 20 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let next = ready.frame
            if next == frame {
                break
            }
            frame = next
        }
        XCTAssertTrue(app.progressIndicators.firstMatch.waitForNonExistence(timeout: 5), "\(name): still loading")
        let attachment = XCTAttachment(screenshot: window.screenshot(), quality: .original)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func assertHorizontallyInside(
        _ inner: XCUIElement, _ outer: XCUIElement, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(inner.exists, "\(what) exists", file: file, line: line)
        XCTAssertTrue(outer.exists, "container of \(what) exists", file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            inner.frame.minX,
            outer.frame.minX - 0.5,
            "\(what) left edge",
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(inner.frame.maxX, outer.frame.maxX + 0.5, "\(what) right edge", file: file, line: line)
    }

    /// The card of the 4,000-character stress review, found by its text: the list scrolls down
    /// (at most 40 steps) until the card exists, since cards are created as they come into view.
    @MainActor
    private func longReviewCard(in app: XCUIApplication) -> XCUIElement? {
        let longText = NSPredicate(
            format: "label BEGINSWITH %@ OR value BEGINSWITH %@",
            "This is a very long review", "This is a very long review"
        )
        let cards = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier MATCHES %@", #"reviews\.card\.[0-9]+"#))
        let card = cards.containing(longText).firstMatch
        let list = app.scrollViews.containing(.any, identifier: "reviews.card.0").firstMatch
        var steps = 0
        while !card.exists, steps < 40 {
            list.scroll(byDeltaX: 0, deltaY: -400)
            steps += 1
        }
        return card.exists ? card : nil
    }

    /// Clickable when the window fits on the display. On a smaller display (the CI runner's
    /// 1024 × 768) the right edge of the window, where the sync button sits, is past the display's
    /// edge, so the check there is that the element exists inside the window.
    @MainActor
    private func assertReachable(
        _ element: XCUIElement, in window: XCUIElement, fits: Bool, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        if fits {
            XCTAssertTrue(element.isHittable, what, file: file, line: line)
        } else {
            XCTAssertTrue(element.exists, "\(what) exists", file: file, line: line)
            assertHorizontallyInside(element, window, what, file: file, line: line)
        }
    }

    /// The window asked for less than the minimum must stop at the minimum. On a display smaller
    /// than the minimum it can only be as large as the display allows, so the check there is that it
    /// is at least that large; it still fails if the window goes below the minimum the display fits.
    @MainActor
    private func assertMinimumSize(_ frame: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let size = frame.size
        let visible = display(of: frame)?.visibleFrame.size ?? minimumWindowSize
        let expected = CGSize(
            width: min(minimumWindowSize.width, visible.width),
            height: min(minimumWindowSize.height, visible.height)
        )
        XCTAssertGreaterThanOrEqual(size.width, expected.width - 1, "width", file: file, line: line)
        XCTAssertGreaterThanOrEqual(size.height, expected.height - 1, "height", file: file, line: line)
        if visible.width >= minimumWindowSize.width {
            XCTAssertEqual(size.width, minimumWindowSize.width, accuracy: 1, "width", file: file, line: line)
        }
        if visible.height >= minimumWindowSize.height {
            XCTAssertEqual(size.height, minimumWindowSize.height, accuracy: 1, "height", file: file, line: line)
        }
    }
}
