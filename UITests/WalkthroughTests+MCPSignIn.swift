import CryptoKit
import XCTest

/// A client signing in to the MCP server on the sample data. This process plays the client and the browser
/// (over loopback, never following a redirect); the person's answer is given in the app's sheet.
@MainActor
extension WalkthroughTests {
    func testMCPSignInOnSampleData() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "sample", "-mcpStateDirectory", "mcp-signin-ui-test-\(UUID().uuidString)"]
        launchOnScreen(app)
        XCTAssertTrue(app.windows["Duostore"].waitForExistence(timeout: 10))
        let elements = app.descendants(matching: .any)
        let port = try turnServerOn(app, elements)
        let origin = "http://127.0.0.1:\(port)"

        try checkDiscovery(origin: origin)
        let clientID = try registerClient(origin: origin)

        // Declined: the browser is sent back with access_denied and the same state.
        let declined = try beginSignIn(origin: origin, clientID: clientID)
        try showSheet(app, elements)
        // Nothing answers by itself: the sheet is still there after a moment.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(elements["sheet.signIn"].exists)
        elements["mcp.signIn.deny"].click()
        let denial = try declined.finish(self)
        XCTAssertEqual(denial.status, 302)
        let denied = try redirectQuery(denial)
        XCTAssertEqual(denied["error"], "access_denied")
        XCTAssertEqual(denied["state"], declined.state)
        XCTAssertNil(denied["code"])
        XCTAssertTrue(waitUntilGone(elements["sheet.signIn"]))

        // Allowed: code, state and issuer come back; the code buys tokens once.
        let allowed = try beginSignIn(origin: origin, clientID: clientID)
        try showSheet(app, elements)
        elements["mcp.signIn.allow"].click()
        let grant = try allowed.finish(self)
        XCTAssertEqual(grant.status, 302)
        let granted = try redirectQuery(grant)
        XCTAssertEqual(granted["state"], allowed.state)
        XCTAssertEqual(granted["iss"], origin)
        let code = try XCTUnwrap(granted["code"])
        XCTAssertTrue(waitUntilGone(elements["sheet.signIn"]))

        let access = try exchange(origin: origin, clientID: clientID, code: code, verifier: allowed.verifier)
        let doc = try call(port: port, token: access, tool: "read_doc", arguments: ["topic": "list_apps"])
        let hash = try XCTUnwrap(doc.data["docHash"] as? String)
        let apps = try call(port: port, token: access, tool: "list_apps", arguments: ["docHash": hash])
        XCTAssertEqual((apps.data["apps"] as? [Any])?.count, 7)
        let again = try tokenRequest(origin: origin, clientID: clientID, code: code, verifier: allowed.verifier)
        XCTAssertEqual(again.status, 400)
        XCTAssertEqual(again.json["error"] as? String, "invalid_grant")

        try checkClientRowAndRevoke(app, elements, port: port, access: access, hash: hash)
        app.terminate()
    }

    // MARK: Steps

    private func turnServerOn(_: XCUIApplication, _ elements: XCUIElementQuery) throws -> Int {
        elements["sidebar.mcp"].click()
        XCTAssertTrue(elements["screen.mcp"].waitForExistence(timeout: 10))
        let state = elements["mcp.server.state"]
        XCTAssertTrue(state.waitForExistence(timeout: 10))
        elements["mcp.server.toggle"].click()
        let isOn = "MCP server is on"
        wait(for: [expectation(
            for: NSPredicate(format: "label == %@ OR value == %@", isOn, isOn), evaluatedWith: state
        )], timeout: 10)
        let address = elements["mcp.server.address"]
        let text = (address.value as? String) ?? address.label
        let port = try XCTUnwrap(Self.port(in: text), "address \(text)")
        // "Add by address" shows the command with the port in use.
        let command = elements["mcp.addByAddress.command"]
        XCTAssertTrue(command.waitForExistence(timeout: 5))
        let shown = (command.value as? String) ?? command.label
        XCTAssertEqual(shown, "claude mcp add --transport http duostore http://127.0.0.1:\(port)/mcp")
        return port
    }

    /// Without credentials `/mcp` points at the resource metadata; both metadata documents load.
    private func checkDiscovery(origin: String) throws {
        let denied = try send(origin + "/mcp", method: "POST", json: ["jsonrpc": "2.0", "id": 1, "method": "ping"])
        XCTAssertEqual(denied.status, 401)
        let challenge = try XCTUnwrap(denied.headers["www-authenticate"])
        XCTAssertTrue(challenge.contains("resource_metadata=\"\(origin)/.well-known/oauth-protected-resource/mcp\""))
        let resource = try send(origin + "/.well-known/oauth-protected-resource/mcp")
        XCTAssertEqual(resource.status, 200)
        XCTAssertEqual(resource.json["resource"] as? String, origin + "/mcp")
        let server = try send(origin + "/.well-known/oauth-authorization-server")
        XCTAssertEqual(server.status, 200)
        XCTAssertEqual(server.json["authorization_endpoint"] as? String, origin + "/authorize")
        XCTAssertEqual(server.json["token_endpoint"] as? String, origin + "/token")
    }

    private func registerClient(origin: String) throws -> String {
        let reply = try send(origin + "/register", method: "POST", json: [
            "client_name": "UI test client", "redirect_uris": [Self.redirect], "token_endpoint_auth_method": "none"
        ])
        XCTAssertEqual(reply.status, 201)
        return try XCTUnwrap(reply.json["client_id"] as? String)
    }

    /// Opens `/authorize` as a browser would and starts the held wait request the waiting page asks for.
    private func beginSignIn(origin: String, clientID: String) throws -> SignInAttempt {
        let verifier = Self.randomText() + Self.randomText()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomText()
        let query = Self.form([
            "response_type": "code", "client_id": clientID, "redirect_uri": Self.redirect,
            "code_challenge": challenge, "code_challenge_method": "S256", "state": state,
            "resource": origin + "/mcp"
        ])
        let page = try send(origin + "/authorize?" + query)
        XCTAssertEqual(page.status, 200)
        let html = try XCTUnwrap(String(bytes: page.data, encoding: .utf8))
        let match = try XCTUnwrap(html.range(
            of: #"url=(/authorize/wait\?request=[A-Za-z0-9_-]+)"#,
            options: .regularExpression
        ))
        let waitPath = String(html[match].dropFirst(4))
        let pending = try start(origin + waitPath)
        return SignInAttempt(verifier: verifier, state: state, pending: pending)
    }

    private func showSheet(_ app: XCUIApplication, _ elements: XCUIElementQuery) throws {
        XCTAssertTrue(elements["sheet.signIn"].waitForExistence(timeout: 15))
        let named = elements.matching(NSPredicate(
            format: "label CONTAINS %@ OR value CONTAINS %@", "UI test client", "UI test client"
        ))
        XCTAssertTrue(named.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(elements["mcp.signIn.deny"].exists)
        XCTAssertTrue(elements["mcp.signIn.allow"].exists)
        // The system dims the screen behind a sheet; the audit measures that scrim, so contrast is skipped here.
        try audit(app, "sign-in sheet", includingContrast: false, sheet: "sheet.signIn")
    }

    private func checkClientRowAndRevoke(
        _ app: XCUIApplication, _ elements: XCUIElementQuery, port: Int, access: String, hash: String
    ) throws {
        elements["sidebar.mcp"].click()
        let row = elements.matching(NSPredicate(
            format: "(label CONTAINS %@ AND label CONTAINS %@) OR (value CONTAINS %@ AND value CONTAINS %@)",
            "UI test client", "Signed in", "UI test client", "Signed in"
        )).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        elements["mcp.client.revoke"].click()
        let confirm = app.buttons["Revoke sign-in"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.click()
        XCTAssertTrue(waitUntilGone(elements["mcp.client.revoke"]))
        XCTAssertEqual(try status(port: port, token: access, tool: "list_apps", arguments: ["docHash": hash]), 401)
        elements["mcp.server.toggle"].click()
        let off = "MCP server is off"
        wait(for: [expectation(
            for: NSPredicate(format: "label == %@ OR value == %@", off, off),
            evaluatedWith: elements["mcp.server.state"]
        )], timeout: 10)
    }

    // MARK: Client side

    private static let redirect = "http://127.0.0.1:49152/callback"

    private func exchange(origin: String, clientID: String, code: String, verifier: String) throws -> String {
        let reply = try tokenRequest(origin: origin, clientID: clientID, code: code, verifier: verifier)
        XCTAssertEqual(reply.status, 200)
        XCTAssertEqual(reply.json["token_type"] as? String, "Bearer")
        return try XCTUnwrap(reply.json["access_token"] as? String)
    }

    private func tokenRequest(origin: String, clientID: String, code: String, verifier: String) throws -> HTTPReply {
        try send(origin + "/token", method: "POST", form: [
            "grant_type": "authorization_code", "client_id": clientID, "code": code, "redirect_uri": Self.redirect,
            "code_verifier": verifier, "resource": origin + "/mcp"
        ])
    }

    private func redirectQuery(_ reply: HTTPReply) throws -> [String: String] {
        let location = try XCTUnwrap(reply.headers["location"])
        XCTAssertTrue(location.hasPrefix(Self.redirect + "?"), "redirects to the registered address")
        let items = try XCTUnwrap(URLComponents(string: location)?.queryItems)
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    private static func randomText() -> String {
        Data(UUID().uuidString.utf8).base64URL.filter { $0 != "=" }
    }

    fileprivate static func form(_ fields: [String: String]) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        return fields.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value)
        }.sorted().joined(separator: "&")
    }
}

// MARK: HTTP as a browser or client would send it

private struct HTTPReply {
    let status: Int
    let headers: [String: String]
    let data: Data

    var json: [String: Any] {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
    }
}

/// A request in flight; `finish` waits for its answer.
private final class PendingRequest: @unchecked Sendable {
    let done: XCTestExpectation
    nonisolated(unsafe) var reply: HTTPReply?

    init(_ done: XCTestExpectation) {
        self.done = done
    }
}

private struct SignInAttempt {
    let verifier: String
    let state: String
    let pending: PendingRequest

    @MainActor
    func finish(_ test: XCTestCase) throws -> HTTPReply {
        test.wait(for: [pending.done], timeout: 20)
        return try XCTUnwrap(pending.reply)
    }
}

/// Answers every redirect with "do not follow", so the `Location` can be read.
private final class KeepRedirects: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private let keepRedirects = KeepRedirects()

@MainActor
private extension WalkthroughTests {
    func start(
        _ address: String, method: String = "GET", body: Data? = nil, type: String? = nil
    ) throws -> PendingRequest {
        var request = try URLRequest(url: XCTUnwrap(URL(string: address)))
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 30
        if let type {
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        let pending = PendingRequest(expectation(description: "\(method) \(address)"))
        let session = URLSession(configuration: .ephemeral, delegate: keepRedirects, delegateQueue: nil)
        session.dataTask(with: request) { data, response, _ in
            let http = response as? HTTPURLResponse
            var headers: [String: String] = [:]
            for (key, value) in http?.allHeaderFields ?? [:] {
                headers[String(describing: key).lowercased()] = String(describing: value)
            }
            pending.reply = HTTPReply(status: http?.statusCode ?? 0, headers: headers, data: data ?? Data())
            pending.done.fulfill()
        }.resume()
        return pending
    }

    func send(_ address: String, method: String = "GET", body: Data? = nil, type: String? = nil) throws -> HTTPReply {
        let pending = try start(address, method: method, body: body, type: type)
        wait(for: [pending.done], timeout: 20)
        return try XCTUnwrap(pending.reply)
    }

    func send(_ address: String, method: String, json: [String: Any]) throws -> HTTPReply {
        try send(address, method: method, body: JSONSerialization.data(withJSONObject: json), type: "application/json")
    }

    func send(_ address: String, method: String, form fields: [String: String]) throws -> HTTPReply {
        let text = Self.form(fields)
        return try send(address, method: method, body: Data(text.utf8), type: "application/x-www-form-urlencoded")
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
