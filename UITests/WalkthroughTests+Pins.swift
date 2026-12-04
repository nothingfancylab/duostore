import XCTest

/// The owner's 30-app case at the minimum window: the pin editor fits inside the window and its
/// last row can be reached; with every app pinned, Sources and MCP stay inside the window.
///
/// Small-display convention (as in `testStressAtMinimumSize`): on a display smaller than the
/// minimum window (the CI runner's 1024 × 768) the window's bottom edge is off the display, so there
/// the bottom rows are checked to exist and sit inside the window's frame instead of being hittable.
@MainActor
extension WalkthroughTests {
    func testPinEditorAndManyPinsAtMinimumSize() {
        let app = XCUIApplication()
        // Ask for less than the minimum: the window opens at the minimum.
        app.launchArguments = ["-scenario", "stress", "-frozenNow", frozenNow, "-windowSize", "600x400"]
        launchOnScreen(app)
        let window = app.windows["Duostore"]
        XCTAssertTrue(window.waitForExistence(timeout: 10))
        let fits = displayFits(window.frame.size, window: window.frame)
        let elements = app.descendants(matching: .any)

        // Expectations come from what the app shows: the apps pinned at start and "All apps · N".
        let sidebarApps = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sidebar.app."))
        let allApps = elements["sidebar.allApps"]
        XCTAssertTrue(allApps.waitForExistence(timeout: 10))
        let appCount = Int(allApps.label.split(separator: "·").last?.trimmingCharacters(in: .whitespaces) ?? "")
        XCTAssertNotNil(appCount, "the All apps row shows a count: \(allApps.label)")
        let pinnedAtStart = sidebarApps.count

        let edit = elements["sidebar.pinned.edit"]
        XCTAssertTrue(edit.waitForExistence(timeout: 10))
        edit.click()
        let editor = elements["sidebar.pinEditor"]
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        assertVerticallyInside(editor, window, "pin editor")

        let rows = editor.checkBoxes.matching(NSPredicate(format: "identifier BEGINSWITH %@", "sidebar.pinEditor.app."))
        XCTAssertEqual(rows.count, appCount ?? 0, "one checkbox per app")
        let result = pinEveryApp(rows, in: app, editor: editor, window: window)
        XCTAssertTrue(result.lastReachable, "the editor's last row can be reached")
        XCTAssertEqual(result.ticked, rows.count - pinnedAtStart, "every app not pinned at start was pinned")
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(editor.waitForNonExistence(timeout: 5))
        for id in result.ids {
            XCTAssertTrue(app.buttons[id].exists, "\(id) is pinned in the sidebar")
        }
        XCTAssertEqual(sidebarApps.count, appCount ?? 0, "every app is pinned in the sidebar")
        let lastID = result.ids.last ?? ""

        for (identifier, what) in [("sidebar.sources", "Sources"), ("sidebar.mcp", "MCP")] {
            let row = elements[identifier]
            XCTAssertTrue(row.waitForExistence(timeout: 5), "\(what) exists")
            assertVerticallyInside(row, window, "\(what) with every app pinned")
            if fits {
                XCTAssertTrue(row.isHittable, "\(what) with every app pinned")
            }
        }
        // The pinned rows scroll: the last one can be reached without pushing the bottom rows away.
        let lastPinned = elements[lastID]
        XCTAssertTrue(lastPinned.waitForExistence(timeout: 5), "the last app is pinned")
        reveal(lastPinned, in: app)
        if fits {
            XCTAssertTrue(lastPinned.isHittable, "the last pinned row can be reached")
        }
        assertVerticallyInside(elements["sidebar.sources"], window, "Sources after scrolling the pins")
    }

    /// Walks the editor's rows top to bottom, scrolling each to the middle of the list, and ticks
    /// every one not ticked yet. Before each click the popover must have settled (0.2 s between
    /// reads before the first click, 0.1 s after); a click counts once its app shows up pinned in the
    /// sidebar. A click that does nothing fails with what the test saw and a screenshot, and stops
    /// the walk (no retry, so an ignored click shows). Returns how many it ticked, the sidebar ids of
    /// all rows in order, and whether the last row was hittable once scrolled to.
    private func pinEveryApp(
        _ rows: XCUIElementQuery, in app: XCUIApplication, editor: XCUIElement, window: XCUIElement
    ) -> PinWalk {
        let list = editor.scrollViews["sidebar.pinEditor.list"]
        let popover = app.popovers.firstMatch
        var ticked = 0
        var ids: [String] = []
        var lastReachable = false
        let count = rows.count
        for index in 0 ..< count {
            let row = rows.element(boundBy: index)
            centre(row, in: list)
            let id = row.identifier
            let sidebarID = id.replacingOccurrences(of: "sidebar.pinEditor.app.", with: "sidebar.app.")
            ids.append(sidebarID)
            if index == count - 1 {
                lastReachable = row.isHittable
            }
            guard (row.value as? Int) == 0 else { continue }
            let settled = waitUntilSettled(row, with: [popover, list], gap: ticked == 0 ? 0.2 : 0.1)
            XCTAssertTrue(settled, "\(id) settled and can be clicked")
            let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: row)
            wait(for: [enabled], timeout: 5)
            let point = CGPoint(x: row.frame.midX, y: row.frame.midY)
            row.click()
            guard app.buttons[sidebarID].waitForExistence(timeout: 10) else {
                XCTFail("\(id) did not pin its app (\(ticked) pinned before it)\n"
                    + clickReport(row, clickedAt: point, popover: popover, window: window))
                return PinWalk(ticked: ticked, ids: ids, lastReachable: lastReachable)
            }
            let checked = expectation(for: NSPredicate(format: "value == 1"), evaluatedWith: row)
            wait(for: [checked], timeout: 5)
            ticked += 1
        }
        return PinWalk(ticked: ticked, ids: ids, lastReachable: lastReachable)
    }

    private func assertVerticallyInside(
        _ inner: XCUIElement, _ outer: XCUIElement, _ what: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(inner.exists, "\(what) exists", file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            inner.frame.minY,
            outer.frame.minY - 0.5,
            "\(what) top edge",
            file: file,
            line: line
        )
        XCTAssertLessThanOrEqual(
            inner.frame.maxY,
            outer.frame.maxY + 0.5,
            "\(what) bottom edge",
            file: file,
            line: line
        )
    }
}

/// What `pinEveryApp` did: how many rows it ticked, every row's sidebar id in order, and whether
/// the last row was hittable once scrolled to.
private struct PinWalk {
    let ticked: Int
    let ids: [String]
    let lastReachable: Bool
}
