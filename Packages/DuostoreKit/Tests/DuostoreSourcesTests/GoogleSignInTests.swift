import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = AdMobFixtures

/// The browser sign-in's pieces: PKCE, the authorization page, the redirect, the one-shot wait, the code
/// exchange and the refresh.
struct GoogleSignInTests {
    // MARK: - PKCE and the page

    @Test func pkceMatchesRFC7636AppendixB() {
        let octets: [UInt8] = [
            116, 24, 223, 180, 151, 153, 224, 37, 79, 250, 96, 125, 216, 173, 187, 186,
            22, 212, 37, 77, 105, 214, 191, 240, 91, 88, 5, 88, 83, 132, 141, 121
        ]
        let pkce = PKCE(octets: Data(octets))
        #expect(pkce.verifier == ["dBjftJeZ4CVP", "mB92K27uhbUJU1p1r_wW1gFWFOEjXk"].joined(separator: "-"))
        #expect(pkce.challenge == ["E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw", "cM"].joined(separator: "-"))
        #expect(!"\(pkce)".contains(pkce.verifier))
        #expect(!String(reflecting: pkce).contains(pkce.verifier))
    }

    @Test func randomVerifiersAreUnreservedAndDiffer() throws {
        let first = try PKCE.random()
        let second = try PKCE.random()
        #expect(first.verifier != second.verifier)
        #expect((43 ... 128).contains(first.verifier.count))
        let unreserved =
            CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        #expect(first.verifier.unicodeScalars.allSatisfy(unreserved.contains))
        #expect(try PKCE.state() != PKCE.state())
    }

    @Test func authorizationPageAsksForReadOnlyAdMobWithPKCE() throws {
        let url = try #require(GoogleAuthorization.url(
            clientID: Fixtures.clientID, redirectURI: "http://127.0.0.1:50123", scope: AdMobClient.scope,
            state: "invented-state", challenge: "invented-challenge"
        ))
        #expect(url.absoluteString.hasPrefix("https://accounts.google.com/o/oauth2/v2/auth?"))
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        #expect(query == [
            "response_type": "code", "client_id": Fixtures.clientID, "redirect_uri": "http://127.0.0.1:50123",
            "scope": "https://www.googleapis.com/auth/admob.readonly", "state": "invented-state",
            "code_challenge": "invented-challenge", "code_challenge_method": "S256", "access_type": "offline",
            "prompt": "consent"
        ])
        // Reserved characters are encoded, so no value can add a parameter.
        #expect(url.absoluteString.contains("redirect_uri=http%3A%2F%2F127.0.0.1%3A50123"))
    }

    // MARK: - The redirect

    private func head(_ target: String, host: String = "127.0.0.1:50123", method: String = "GET") -> String {
        "\(method) \(target) HTTP/1.1\r\nHost: \(host)\r\nAccept: text/html"
    }

    @Test func theMatchingStateBringsTheCode() {
        let outcome = RedirectRequest.outcome(head("/?state=s1&code=c1&scope=x"), state: "s1", port: 50123)
        #expect(outcome == .code("c1"))
    }

    @Test func aWrongStateFails() {
        #expect(RedirectRequest.outcome(head("/?state=other&code=c1"), state: "s1", port: 50123)
            == .failure(RedirectRequest.wrongState))
        #expect(RedirectRequest.outcome(head("/?code=c1"), state: "s1", port: 50123)
            == .failure(RedirectRequest.wrongState))
    }

    @Test func anErrorParameterFailsWithAFixedSentence() {
        #expect(RedirectRequest.outcome(head("/?state=s1&error=access_denied"), state: "s1", port: 50123)
            == .failure(RedirectRequest.denied))
        let other = RedirectRequest.outcome(head("/?state=s1&error=invented_error"), state: "s1", port: 50123)
        #expect(other == .failure(RedirectRequest.notFinished))
        #expect(RedirectRequest.notFinished.message.contains("invented") == false)
        #expect(RedirectRequest.outcome(head("/?state=s1&code="), state: "s1", port: 50123)
            == .failure(RedirectRequest.notFinished))
    }

    @Test func otherRequestsAreIgnored() {
        for request in [
            head("/favicon.ico"), head("/"), head("/?state=s1&code=c1", method: "POST"),
            head("/callback?state=s1&code=c1"), head("/?state=s1&code=c1", host: "evil.example:50123"),
            head("/?state=s1&code=c1", host: "127.0.0.1:1"), head("/?other=1"), "garbage"
        ] {
            #expect(RedirectRequest.outcome(request, state: "s1", port: 50123) == .ignore)
        }
    }

    @Test func theAnswerIsTheFixedPage() {
        let page = String(bytes: RedirectRequest.response(for: .code("c1")), encoding: .utf8) ?? ""
        #expect(page.hasPrefix("HTTP/1.1 200 OK\r\n"))
        #expect(page.contains("You can close this window and return to Duostore."))
        #expect(!page.contains("c1"))
        let failed = String(bytes: RedirectRequest.response(for: .failure(RedirectRequest.wrongState)), encoding: .utf8)
        #expect(failed == page)
        let ignored = String(bytes: RedirectRequest.response(for: .ignore), encoding: .utf8) ?? ""
        #expect(ignored.hasPrefix("HTTP/1.1 404 Not Found\r\n"))
    }

    // MARK: - The wait

    @Test func theFirstResultWins() async throws {
        let shot = OneShot()
        #expect(shot.finish(.success("first")))
        #expect(!shot.finish(.success("second")))
        let code = try await shot.wait(timeout: .seconds(60)) { try await Task.sleep(for: $0) }
        #expect(code == "first")
    }

    @Test func theWaitTimesOut() async {
        let shot = OneShot()
        await #expect(throws: RedirectRequest.timedOut) {
            try await shot.wait(timeout: .seconds(300)) { _ in }
        }
        #expect(RedirectRequest.timedOut.message.contains("5 minutes"))
    }

    @Test func cancellingStopsTheWait() async {
        let shot = OneShot()
        let task = Task { try await shot.wait(timeout: .seconds(300)) { try await Task.sleep(for: $0) } }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(shot.isFinished)
    }

    /// The one test with a socket: a real listener on 127.0.0.1 answers one redirect, then stops.
    @Test func theLoopbackReceiverTakesExactlyOneRedirect() async throws {
        let receiver = try await LoopbackReceiver.start(state: "s1")
        #expect(receiver.redirectURI.hasPrefix("http://127.0.0.1:"))
        let waiting = Task { try await receiver.code() }
        let session = URLSession(configuration: .ephemeral)
        let base = try #require(URL(string: receiver.redirectURI))
        let (_, ignored) = try await session.data(from: base.appending(path: "favicon.ico"))
        #expect((ignored as? HTTPURLResponse)?.statusCode == 404)
        var components = try #require(URLComponents(url: base, resolvingAgainstBaseURL: false))
        components.path = "/"
        components.queryItems = [URLQueryItem(name: "state", value: "s1"), URLQueryItem(name: "code", value: "c1")]
        let url = try #require(components.url)
        let (page, response) = try await session.data(from: url)
        #expect((response as? HTTPURLResponse)?.statusCode == 200)
        #expect(String(bytes: page, encoding: .utf8)?.contains("You can close this window") == true)
        #expect(try await waiting.value == "c1")
        // Listening ended with the one answer.
        await #expect(throws: (any Error).self) { _ = try await session.data(from: url) }
    }

    // MARK: - Exchange and refresh

    private func client(_ transport: ScriptedTransport) -> GoogleOAuthClient {
        GoogleOAuthClient(clientID: Fixtures.clientID, clientSecret: Fixtures.clientSecret, transport: transport)
    }

    @Test func theExchangeSendsTheCodeAndTheVerifier() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(refresh: true))
        let tokens = try await client(transport).exchange(
            code: "invented-code", verifier: "invented-verifier", redirectURI: "http://127.0.0.1:50123"
        )
        #expect(tokens.refreshToken == Fixtures.refreshToken)
        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == "https://oauth2.googleapis.com/token")
        #expect(request.httpMethod == "POST")
        #expect(Fixtures.form(request) == [
            "grant_type": "authorization_code", "code": "invented-code", "code_verifier": "invented-verifier",
            "client_id": Fixtures.clientID, "client_secret": Fixtures.clientSecret,
            "redirect_uri": "http://127.0.0.1:50123"
        ])
    }

    @Test func theRefreshSendsTheRefreshToken() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        let tokens = try await client(transport).refresh(Fixtures.refreshToken)
        #expect(tokens.accessToken == Fixtures.accessToken)
        #expect(try Fixtures.form(#require(transport.requests.first)) == [
            "grant_type": "refresh_token", "refresh_token": Fixtures.refreshToken,
            "client_id": Fixtures.clientID, "client_secret": Fixtures.clientSecret
        ])
    }

    @Test func refusalsMapToFixedCases() async throws {
        let cases: [String: (status: Int, error: SourceError)] = [
            "invalid_grant": (400, .unauthorized), "invalid_client": (401, .invalidKey),
            "invalid_request": (400, .http(status: 400, code: nil))
        ]
        for (code, (status, expected)) in cases {
            let transport = ScriptedTransport()
            transport.enqueue(path: Fixtures.tokenPath, status: status, body: Fixtures.errorBody(code))
            await #expect(throws: expected) { try await client(transport).refresh(Fixtures.refreshToken) }
        }
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, status: 400, body: Fixtures.errorBody("invalid_grant"))
        await #expect(throws: GoogleOAuthClient.signInFailed) {
            try await client(transport).exchange(code: "c", verifier: "v", redirectURI: "http://127.0.0.1:1")
        }
    }

    // MARK: - The whole sign-in

    @Test func theSignInLinksThePageTheRedirectAndTheExchange() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(refresh: true))
        let browser = ScriptedBrowser()
        let token = try await browser.signIn.refreshToken(client: client(transport), scope: AdMobClient.scope)
        #expect(token == Fixtures.refreshToken)
        let page = try #require(browser.pages.first)
        let items = URLComponents(url: page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        let receiver = try #require(browser.lastReceiver)
        #expect(query["state"] == receiver.state)
        #expect(query["redirect_uri"] == receiver.redirectURI)
        #expect(receiver.isStopped)
        let sent = try Fixtures.form(#require(transport.requests.first))
        let verifier = try #require(sent["code_verifier"])
        let challenge = GooglePlayTokenSource.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        #expect(query["code_challenge"] == challenge)
        #expect(sent["code"] == "invented-code")
        #expect(sent["redirect_uri"] == receiver.redirectURI)
    }

    @Test func aSignInWithoutARefreshTokenFails() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(refresh: false))
        await #expect(throws: GoogleOAuthClient.noRefreshToken) {
            try await ScriptedBrowser().signIn.refreshToken(client: client(transport), scope: AdMobClient.scope)
        }
    }

    @Test func aFailedRedirectMakesNoExchange() async {
        let transport = ScriptedTransport()
        let browser = ScriptedBrowser(answer: .failure(RedirectRequest.denied))
        await #expect(throws: RedirectRequest.denied) {
            try await browser.signIn.refreshToken(client: client(transport), scope: AdMobClient.scope)
        }
        #expect(transport.requests.isEmpty)
        #expect(browser.lastReceiver?.isStopped == true)
    }
}
