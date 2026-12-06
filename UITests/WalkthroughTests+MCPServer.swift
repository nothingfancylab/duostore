import AppKit
import XCTest

/// The MCP server on the sample data: turn it on, create a token, call it from this process over
/// loopback, see the call in the activity, revoke the token and see the same call refused.
@MainActor
extension WalkthroughTests {
    func testMCPServerOnSampleData() throws {
        // A name, not a path: the sandboxed app keeps its state in its own temporary directory.
        let stateName = "mcp-ui-test-\(UUID().uuidString)"
        // Also when the test fails: the pasteboard held a set-up line with a token.
        addTeardownBlock { NSPasteboard.general.clearContents() }
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-mcpStateDirectory", stateName]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))

        let elements = app.descendants(matching: .any)
        elements["sidebar.mcp"].click()
        XCTAssertTrue(elements["screen.mcp"].waitForExistence(timeout: 10))
        XCTAssertFalse(elements["mcp.banner"].exists, "the server is real: no preview notice")
        let textIs = "label == %@ OR value == %@"
        let state = elements["mcp.server.state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        wait(for: [expectation(
            for: NSPredicate(format: textIs, "MCP server is off", "MCP server is off"), evaluatedWith: state
        )], timeout: 5)

        // Turn on: the state says on and the address has a port from the range.
        let toggle = elements["mcp.server.toggle"]
        XCTAssertTrue(toggle.isEnabled)
        toggle.click()
        wait(for: [expectation(
            for: NSPredicate(format: textIs, "MCP server is on", "MCP server is on"), evaluatedWith: state
        )], timeout: 10)
        let address = elements["mcp.server.address"]
        let addressText = (address.value as? String) ?? address.label
        let port = try XCTUnwrap(Self.port(in: addressText), "address \(addressText)")
        XCTAssertTrue((8765 ... 8775).contains(port))

        let token = try createToken(app, elements, address: addressText)

        // Read the documentation, then call list_apps: 7 sample apps.
        let doc = try call(port: port, token: token, tool: "read_doc", arguments: ["topic": "list_apps"])
        let hash = try XCTUnwrap(doc.data["docHash"] as? String)
        let apps = try call(port: port, token: token, tool: "list_apps", arguments: ["docHash": hash])
        XCTAssertEqual((apps.data["apps"] as? [Any])?.count, 7)

        // The activity (refreshed every two seconds) shows the call under the token's name.
        let activityRow = app.descendants(matching: .any)
            .matching(NSPredicate(
                format: "(label CONTAINS %@ AND label CONTAINS %@) OR (value CONTAINS %@ AND value CONTAINS %@)",
                "list_apps", "UI test", "list_apps", "UI test"
            ))
            .firstMatch
        XCTAssertTrue(activityRow.waitForExistence(timeout: 15))

        // Revoke: the same request is now refused.
        elements["mcp.client.revoke"].click()
        let confirm = app.buttons["Revoke token"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(waitUntilGone(elements["mcp.client.revoke"]))
        XCTAssertEqual(try status(port: port, token: token, tool: "list_apps", arguments: ["docHash": hash]), 401)

        toggle.click()
        wait(for: [expectation(
            for: NSPredicate(format: textIs, "MCP server is off", "MCP server is off"), evaluatedWith: state
        )], timeout: 10)
        app.terminate()
    }

    // MARK: Helpers

    /// "+ New token" for "UI test": the pasteboard stays clear until "Copy", then holds the set-up line.
    /// Returns the token, read from the pasteboard because the sheet keeps it out of accessibility values.
    private func createToken(_ app: XCUIApplication, _ elements: XCUIElementQuery, address: String) throws -> String {
        NSPasteboard.general.clearContents()
        elements["mcp.newToken"].click()
        let name = elements["mcp.newToken.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.click()
        name.typeText("UI test")
        elements["mcp.newToken.create"].click()
        let copy = elements["mcp.newToken.copy"]
        XCTAssertTrue(copy.waitForExistence(timeout: 5))
        XCTAssertTrue(elements["mcp.newToken.value"].exists)
        XCTAssertFalse((NSPasteboard.general.string(forType: .string) ?? "").contains("dsk_"), "not copied before Copy")
        copy.click()
        let line = try XCTUnwrap(NSPasteboard.general.string(forType: .string))
        XCTAssertTrue(line.hasPrefix("claude mcp add --transport http duostore \(address) --header "))
        let token = try XCTUnwrap(Self.token(in: line))
        XCTAssertFalse(app.debugDescription.contains(token), "the token is not in the accessibility tree")
        // The system dims the screen behind a sheet; the audit measures that scrim, so contrast is skipped here.
        try audit(app, "new token sheet", includingContrast: false)
        elements["mcp.newToken.done"].click()
        XCTAssertTrue(elements["mcp.client.revoke"].waitForExistence(timeout: 10))
        try audit(app, "MCP screen")
        return token
    }

    static func port(in text: String) -> Int? {
        guard let range = text.range(of: #"127\.0\.0\.1:(\d+)/mcp"#, options: .regularExpression) else { return nil }
        let digits = text[range].drop { $0 != ":" }.dropFirst().prefix { $0.isNumber }
        return Int(digits)
    }

    private static func token(in text: String) -> String? {
        text.range(of: #"dsk_[A-Za-z0-9_-]{43}"#, options: .regularExpression).map { String(text[$0]) }
    }

    func waitUntilGone(_ element: XCUIElement) -> Bool {
        let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: element)
        return XCTWaiter().wait(for: [gone], timeout: 10) == .completed
    }

    struct Envelope {
        let data: [String: Any]
    }

    /// `tools/call` over loopback with the bearer token; the tool's JSON envelope.
    func call(port: Int, token: String, tool: String, arguments: [String: Any]) throws -> Envelope {
        let (code, data) = try post(port: port, token: token, tool: tool, arguments: arguments)
        XCTAssertEqual(code, 200)
        let reply = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let result = try XCTUnwrap(reply["result"] as? [String: Any])
        let content = try XCTUnwrap((result["content"] as? [[String: Any]])?.first)
        let text = try XCTUnwrap(content["text"] as? String)
        let envelope = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        return try Envelope(data: XCTUnwrap(envelope["data"] as? [String: Any]))
    }

    func status(port: Int, token: String, tool: String, arguments: [String: Any]) throws -> Int {
        try post(port: port, token: token, tool: tool, arguments: arguments).0
    }

    private func post(port: Int, token: String, tool: String, arguments: [String: Any]) throws -> (Int, Data) {
        let body: [String: Any] = [
            "jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": ["name": tool, "arguments": arguments]
        ]
        var request = try URLRequest(url: XCTUnwrap(URL(string: "http://127.0.0.1:\(port)/mcp")))
        request.httpMethod = "POST"
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let done = expectation(description: "response")
        nonisolated(unsafe) var result: (Int, Data)?
        URLSession(configuration: .ephemeral).dataTask(with: request) { data, response, _ in
            result = ((response as? HTTPURLResponse)?.statusCode ?? 0, data ?? Data())
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 15)
        return try XCTUnwrap(result)
    }

    /// The accessibility audit on what is showing. Where the display is smaller than the window the
    /// contrast check is skipped, as in `testAccessibilityAudit`.
    func audit(
        _ app: XCUIApplication, _ what: String, includingContrast: Bool = true,
        sheet identifier: String = "sheet.newToken"
    ) throws {
        var types = XCUIAccessibilityAuditType.all
        let frame = app.windows["Duostore"].frame
        if !includingContrast || !displayFits(frame.size, window: frame) {
            types.remove(.contrast)
        }
        var issues: [String] = []
        let sheet = app.descendants(matching: .any)[identifier]
        let sheetFrame = sheet.exists ? sheet.frame : .null
        try app.performAccessibilityAudit(for: types) { issue in
            // AppKit hosts a sheet in an unlabelled group of the sheet's own size. It is not an element
            // of ours and cannot be labelled, so the one "no description" finding on it is ignored.
            if issue.auditType == .sufficientElementDescription, let element = issue.element {
                let unnamedGroup = element.elementType == .group && element.identifier.isEmpty
                    && element.label.isEmpty
                if unnamedGroup, element.frame == sheetFrame {
                    return true
                }
            }
            // Contrast is read from the screen: an element scrolled below the window's edge has none to read.
            if issue.auditType == .contrast, let element = issue.element, !frame.contains(element.frame) {
                return true
            }
            var line = "type \(issue.auditType.rawValue): \(issue.compactDescription) (\(issue.detailedDescription))"
            if let element = issue.element {
                let frame = element.frame
                line += " | element type \(element.elementType.rawValue), id \"\(element.identifier)\", "
                    + "label \"\(element.label)\", frame \(Int(frame.minX)),\(Int(frame.minY)) "
                    + "\(Int(frame.width))x\(Int(frame.height)), \(element.debugDescription)"
            } else {
                line += " | no element"
            }
            issues.append(line)
            return true
        }
        XCTAssertTrue(
            issues.isEmpty,
            "\(what): \(issues.count) accessibility issue(s):\n" + issues.joined(separator: "\n")
        )
    }
}
