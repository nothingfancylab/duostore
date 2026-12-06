import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

@Suite(.serialized) struct SignInRefusalTests {
    @Test func theMetadataDocumentsHaveExactlyTheseFields() async throws {
        let fixture = try await SignInFixture.start(19130 ... 19132)
        defer { Task { await fixture.server.stop() } }
        let origin = fixture.origin
        let unauthorized = try await fixture.listTools("")
        #expect(unauthorized.status == 401)
        let metadata = "\(origin)/.well-known/oauth-protected-resource/mcp"
        #expect(unauthorized.header("WWW-Authenticate") == "Bearer resource_metadata=\"\(metadata)\"")
        // A Host the server refuses is never echoed into the address.
        let foreignHost = try await raw(
            port: fixture.port, lines: ["POST /mcp HTTP/1.1", "Host: evil.example", "Content-Type: application/json"],
            body: "{}"
        )
        #expect(foreignHost.status == 401)
        #expect(foreignHost.header("WWW-Authenticate") == "Bearer resource_metadata=\"\(metadata)\"")
        let resource: JSONValue = ["resource": .string("\(origin)/mcp"), "authorization_servers": [.string(origin)]]
        for path in ["/.well-known/oauth-protected-resource/mcp", "/.well-known/oauth-protected-resource"] {
            let reply = try await fixture.get(path)
            #expect(reply.status == 200)
            #expect(reply.header("Content-Type") == "application/json")
            #expect(try json(reply) == resource)
        }
        let server = try await json(fixture.get("/.well-known/oauth-authorization-server"))
        #expect(server == [
            "issuer": .string(origin),
            "authorization_endpoint": .string("\(origin)/authorize"),
            "token_endpoint": .string("\(origin)/token"),
            "registration_endpoint": .string("\(origin)/register"),
            "response_types_supported": ["code"],
            "grant_types_supported": ["authorization_code", "refresh_token"],
            "code_challenge_methods_supported": ["S256"],
            "token_endpoint_auth_methods_supported": ["none"],
            "authorization_response_iss_parameter_supported": true
        ])
        // Reached as localhost, the addresses say localhost; any other Host is refused.
        let local = try await json(fixture.get(
            "/.well-known/oauth-authorization-server",
            host: "localhost:\(fixture.port)"
        ))
        #expect(local["issuer"]?.stringValue == "http://localhost:\(fixture.port)")
        #expect(try await fixture.get("/.well-known/oauth-authorization-server", host: "evil.example").status == 421)
        #expect(try await fixture.get("/token").status == 405)
    }

    @Test func registrationTakesLoopbackRedirectsOnly() async throws {
        let fixture = try await SignInFixture.start(19133 ... 19135)
        defer { Task { await fixture.server.stop() } }
        let refused = ["https://localhost/cb", "http://evil.example/cb", "http://user@localhost/cb",
                       "http://localhost/cb#x", "http://127.0.0.2/cb", "app://callback"]
        for redirect in refused {
            let reply = try await fixture.post(
                "/register", body: #"{"redirect_uris":["\#(redirect)"]}"#, type: "application/json"
            )
            #expect(reply.status == 400, "\(redirect)")
        }
        let secret = try await fixture.post(
            "/register",
            body: #"{"redirect_uris":["http://127.0.0.1/cb"],"token_endpoint_auth_method":"client_secret_basic"}"#,
            type: "application/json"
        )
        #expect(secret.status == 400)
        let accepted = try await fixture.post(
            "/register", body: #"{"redirect_uris":["http://[::1]:9/cb"],"application_type":"native"}"#,
            type: "application/json"
        )
        #expect(accepted.status == 201)
        let body = try json(accepted)
        #expect(body["client_name"]?.stringValue == "Unnamed client")
        #expect(body["token_endpoint_auth_method"]?.stringValue == "none")
        #expect(body["client_secret"] == nil)
        let foreign = try await fixture.post(
            "/register", body: #"{"redirect_uris":["http://127.0.0.1/cb"]}"#, type: "application/json",
            extra: ["Origin: https://evil.example"]
        )
        #expect(foreign.status == 403)
    }

    @Test func authorizeRefusesWithAPageAndNeverRedirects() async throws {
        let fixture = try await SignInFixture.start(19136 ... 19138)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("refuse")
        let clientID = try await fixture.register()
        let cases: [[String: String?]] = [
            ["client_id": "unknown"],
            ["redirect_uri": "http://localhost:4567/other"],
            ["redirect_uri": "http://127.0.0.1:4567/callback"],
            ["redirect_uri": "https://evil.example/callback"],
            ["code_challenge": nil],
            ["code_challenge_method": "plain"],
            ["resource": nil],
            ["resource": "http://127.0.0.1:1/mcp"],
            ["response_type": "token"]
        ]
        for overrides in cases {
            let reply = try await fixture.authorize(clientID, verifier: verifier, overrides: overrides)
            #expect(reply.status == 400, "\(overrides)")
            #expect(reply.header("Location") == nil)
        }
        #expect(await fixture.broker.pendingRequest() == nil)
        // Another port on the same loopback address is the same redirect (RFC 8252).
        #expect(try await fixture.authorize(
            clientID, verifier: verifier, overrides: ["redirect_uri": "http://localhost:9999/callback"]
        ).status == 200)
    }

    @Test func aSecondSignInIsRefusedWhileOneWaits() async throws {
        let fixture = try await SignInFixture.start(19139 ... 19141)
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("busy")
        let first = try await fixture.register()
        let second = try await fixture.register()
        #expect(try await fixture.authorize(first, verifier: verifier).status == 200)
        let busy = try await fixture.authorize(second, verifier: verifier)
        #expect(busy.status == 409)
        #expect(busy.body.contains("Another sign-in is waiting"))
        let id = try #require(await fixture.broker.pendingRequest()?.id)
        await fixture.broker.decide(id, allow: false)
        #expect(try await fixture.authorize(second, verifier: verifier).status == 200)
    }

    @Test func denialAndTimeoutSendTheBrowserBackWithAccessDenied() async throws {
        let fixture = try await SignInFixture.start(19142 ... 19144, approvalTimeout: .milliseconds(600))
        defer { Task { await fixture.server.stop() } }
        let verifier = SignInFixture.makeVerifier("deny")
        let clientID = try await fixture.register()
        _ = try await fixture.authorize(clientID, verifier: verifier, state: "one")
        let denied = try #require(await fixture.broker.pendingRequest()?.id)
        await fixture.broker.decide(denied, allow: false)
        // A second answer, or one for another id, changes nothing.
        await fixture.broker.decide(denied, allow: true)
        let deniedReply = try await fixture.get("\(OAuthPages.waitPath)?request=\(denied)")
        #expect(deniedReply.status == 302)
        let deniedQuery = try SignInFixture.query(#require(deniedReply.header("Location")))
        #expect(deniedQuery == ["error": "access_denied", "state": "one", "iss": fixture.origin])
        // Asking again gives the same answer.
        #expect(try await fixture.get("\(OAuthPages.waitPath)?request=\(denied)").header("Location")
            == deniedReply.header("Location"))

        _ = try await fixture.authorize(clientID, verifier: verifier, state: "two")
        let timedOut = try #require(await fixture.broker.pendingRequest()?.id)
        let reply = try await fixture.get("\(OAuthPages.waitPath)?request=\(timedOut)")
        #expect(reply.status == 302)
        #expect(try SignInFixture.query(#require(reply.header("Location")))["error"] == "access_denied")
        #expect(await fixture.broker.pendingRequest() == nil)
        #expect(try await fixture.get("\(OAuthPages.waitPath)?request=unknown").status == 404)
    }

    @Test func aLongWaitIsServedTheWaitingPageAgain() async throws {
        let fixture = try await SignInFixture.start(19145 ... 19147, hold: .milliseconds(300))
        defer { Task { await fixture.server.stop() } }
        let clientID = try await fixture.register()
        _ = try await fixture.authorize(clientID, verifier: SignInFixture.makeVerifier("hold"))
        let id = try #require(await fixture.broker.pendingRequest()?.id)
        let reply = try await fixture.get("\(OAuthPages.waitPath)?request=\(id)")
        #expect(reply.status == 200)
        #expect(reply.body.contains("http-equiv=\"refresh\""))
        #expect(await fixture.broker.pendingRequest()?.id == id)
        await fixture.server.stop()
        #expect(await fixture.broker.pendingRequest() == nil)
    }

    @Test func theTokenEndpointRefusesBadRequests() async throws {
        let fixture = try await SignInFixture.start(19148 ... 19150)
        defer { Task { await fixture.server.stop() } }
        #expect(try await json(fixture.form([("grant_type", "password"), ("client_id", "x")]))["error"]?
            .stringValue == "unsupported_grant_type")
        #expect(try await json(fixture.form([("grant_type", "authorization_code"), ("client_id", "x")]))["error"]?
            .stringValue == "invalid_request")
        #expect(try await json(fixture.form([("grant_type", "refresh_token")]))["error"]?
            .stringValue == "invalid_request")
        let target = try await fixture.form([
            ("grant_type", "refresh_token"), ("client_id", "x"), ("refresh_token", "y"),
            ("resource", "https://evil.example/mcp")
        ])
        #expect(try json(target)["error"]?.stringValue == "invalid_target")
        let foreign = try await fixture.form([("grant_type", "refresh_token")], extra: ["Origin: https://evil.example"])
        #expect(foreign.status == 403)
        let big = try await fixture.post(
            "/token", body: String(repeating: "a", count: 20000), type: "application/x-www-form-urlencoded"
        )
        #expect(big.status == 400)
    }
}
