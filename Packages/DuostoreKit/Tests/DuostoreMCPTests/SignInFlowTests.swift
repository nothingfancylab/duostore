import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

@Suite(.serialized) struct SignInFlowTests {
    @Test func aClientSignsInCallsToolsAndRefreshes() async throws {
        let fixture = try await SignInFixture.start(19100 ... 19102)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("happy")
        let clientID = try await fixture.register()
        let page = try await fixture.authorize(clientID, verifier: verifier, state: "a b+c")
        #expect(page.status == 200)
        #expect(page.body.contains("Approve this in Duostore"))
        #expect(!page.body.contains("<script"))
        // The mark is drawn in the page: nothing is loaded from anywhere.
        #expect(page.body.contains("<svg") && !page.body.contains("<img") && !page.body.contains("src="))
        #expect(!page.body.contains("https://") && !page.body.contains("url(http"))
        let request = try #require(await fixture.broker.pendingRequest())
        #expect(request.clientName == "Claude Code")
        #expect(request.redirectHost == "localhost")
        #expect(page.body.contains("/authorize/wait?request=\(request.id)"))

        // The browser waits; the person allows in the app while it does.
        let waiting = Task.detached { try await fixture.get("\(OAuthPages.waitPath)?request=\(request.id)") }
        try await Task.sleep(for: .milliseconds(300))
        await fixture.broker.decide(request.id, allow: true)
        let redirect = try await waiting.value
        #expect(redirect.status == 302)
        let location = try #require(redirect.header("Location"))
        #expect(location.hasPrefix("http://localhost:4567/callback?code="))
        let parameters = SignInFixture.query(location)
        #expect(parameters["state"] == "a b+c")
        #expect(parameters["iss"] == fixture.origin)
        #expect(await fixture.broker.pendingRequest() == nil)

        let exchanged = try await fixture.exchange(#require(parameters["code"]), clientID: clientID, verifier: verifier)
        #expect(exchanged.status == 200)
        #expect(exchanged.header("Cache-Control") == "no-store")
        let body = try json(exchanged)
        #expect(body["token_type"]?.stringValue == "Bearer")
        #expect(body["expires_in"]?.intValue == 3600)
        let access = try #require(body["access_token"]?.stringValue)
        let refresh = try #require(body["refresh_token"]?.stringValue)
        #expect(access.hasPrefix("dsa_") && refresh.hasPrefix("dsr_"))

        #expect(try await fixture.listTools(access).status == 200)
        let clients = await fixture.tokens.clients()
        #expect(clients.map(\.name) == ["Claude Code"])
        #expect(clients.first?.access == .signIn)
        #expect(clients.first?.id == clientID)

        let rotated = try await fixture.refresh(refresh, clientID: clientID)
        #expect(rotated.status == 200)
        let newAccess = try #require(json(rotated)["access_token"]?.stringValue)
        let newRefresh = try #require(json(rotated)["refresh_token"]?.stringValue)
        #expect(newRefresh != refresh)
        #expect(try await fixture.listTools(newAccess).status == 200)
        #expect(try await fixture.listTools(access).status == 401)
        let reused = try await fixture.refresh(refresh, clientID: clientID)
        #expect(reused.status == 400)
        #expect(try json(reused)["error"]?.stringValue == "invalid_grant")
        #expect(try await fixture.refresh(newRefresh, clientID: clientID).status == 200)
    }

    @Test func callsAreRecordedUnderTheSignedInName() async throws {
        let fixture = try await SignInFixture.start(19103 ... 19105)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("activity")
        let (clientID, code) = try await fixture.signInCode(verifier: verifier)
        let access = try #require(await json(fixture.exchange(
            code,
            clientID: clientID,
            verifier: verifier
        ))["access_token"]?
            .stringValue)
        let client = try #require(await fixture.tokens.client(for: access))
        _ = await fixture.harness.router.call("list_apps", arguments: ["docHash": "stale"], client: client.name)
        #expect(await fixture.harness.activity.entries().first?.client == "Claude Code")
    }

    @Test func aWrongVerifierOrAReusedCodeIsRefused() async throws {
        let fixture = try await SignInFixture.start(19106 ... 19108)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("right")
        let (clientID, code) = try await fixture.signInCode(verifier: verifier)
        let wrong = try await fixture.exchange(code, clientID: clientID, verifier: SignInFixture.makeVerifier("wrong"))
        #expect(wrong.status == 400)
        #expect(try json(wrong)["error"]?.stringValue == "invalid_grant")
        // The code is gone after the first try.
        #expect(try await fixture.exchange(code, clientID: clientID, verifier: verifier).status == 400)
        #expect(await fixture.tokens.clients().isEmpty)
    }

    @Test func aCodeIsSingleUseAndExpires() async throws {
        let fixture = try await SignInFixture.start(19109 ... 19111)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("once")
        let first = try await fixture.signInCode(verifier: verifier)
        #expect(try await fixture.exchange(first.code, clientID: first.clientID, verifier: verifier).status == 200)
        #expect(try await fixture.exchange(first.code, clientID: first.clientID, verifier: verifier).status == 400)

        let late = try await fixture.signInCode(verifier: verifier)
        fixture.clock.advance(61)
        let expired = try await fixture.exchange(late.code, clientID: late.clientID, verifier: verifier)
        #expect(expired.status == 400)
        #expect(try json(expired)["error"]?.stringValue == "invalid_grant")
    }

    @Test func anExpiredAccessTokenGets401WithTheMetadataAddress() async throws {
        let fixture = try await SignInFixture.start(19112 ... 19114)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("expiry")
        let (clientID, code) = try await fixture.signInCode(verifier: verifier)
        let tokens = try await json(fixture.exchange(code, clientID: clientID, verifier: verifier))
        let access = try #require(tokens["access_token"]?.stringValue)
        fixture.clock.advance(3599)
        #expect(try await fixture.listTools(access).status == 200)
        fixture.clock.advance(2)
        let expired = try await fixture.listTools(access)
        #expect(expired.status == 401)
        #expect(expired.header("WWW-Authenticate")?.contains("resource_metadata=") == true)
        // The refresh token still works after the access token expired.
        let refresh = try #require(tokens["refresh_token"]?.stringValue)
        #expect(try await fixture.refresh(refresh, clientID: clientID).status == 200)
    }

    @Test func removingASignedInClientRevokesBothTokens() async throws {
        let fixture = try await SignInFixture.start(19115 ... 19117)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("remove")
        let (clientID, code) = try await fixture.signInCode(verifier: verifier)
        let tokens = try await json(fixture.exchange(code, clientID: clientID, verifier: verifier))
        let access = try #require(tokens["access_token"]?.stringValue)
        try await fixture.tokens.revoke(clientID)
        #expect(try await fixture.listTools(access).status == 401)
        let refused = try await fixture.refresh(#require(tokens["refresh_token"]?.stringValue), clientID: clientID)
        #expect(refused.status == 401)
        #expect(try json(refused)["error"]?.stringValue == "invalid_client")
        #expect(await fixture.tokens.clients().isEmpty)
    }

    @Test func aClientAllowedBeforeCanSignInAgainUnderTheSameID() async throws {
        let fixture = try await SignInFixture.start(19118 ... 19120)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("again")
        let (clientID, code) = try await fixture.signInCode(verifier: verifier)
        let first = try await json(fixture.exchange(code, clientID: clientID, verifier: verifier))
        // Long after the registration expired in memory.
        fixture.clock.advance(3 * 3600)
        #expect(try await fixture.authorize(clientID, verifier: verifier).status == 200)
        let id = try #require(await fixture.broker.pendingRequest()?.id)
        await fixture.broker.decide(id, allow: true)
        let location = try #require(try await fixture.get("\(OAuthPages.waitPath)?request=\(id)").header("Location"))
        let again = try await fixture.exchange(
            #require(SignInFixture.query(location)["code"]), clientID: clientID, verifier: verifier
        )
        #expect(again.status == 200)
        #expect(await fixture.tokens.clients().count == 1)
        let oldRefresh = try #require(first["refresh_token"]?.stringValue)
        #expect(try await fixture.refresh(oldRefresh, clientID: clientID).status == 400)
    }

    @Test func aStaticTokenStillWorksBesideSignIns() async throws {
        let fixture = try await SignInFixture.start(19121 ... 19123)
        defer { Task { await fixture.server.stop() } }
        let token = try await fixture.tokens.create(named: "Desk")
        #expect(try await fixture.listTools(token).status == 200)
        let clients = await fixture.tokens.clients()
        #expect(clients.first?.access == .token)
        // A token of the right length with another prefix is not a token.
        let other = "dsx_" + String(token.dropFirst(4))
        #expect(try await fixture.listTools(other).status == 401)
    }
}
