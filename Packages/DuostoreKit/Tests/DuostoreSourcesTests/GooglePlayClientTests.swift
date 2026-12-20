import DuostoreCore
@testable import DuostoreSources
import Foundation
import Security
import Testing

private typealias Fixtures = GooglePlayFixtures

/// The token exchange, the reviews list and the reply, over a scripted transport.
struct GooglePlayClientTests {
    private static let package = "com.example.app"
    private let clock = TestClock()

    private func client(_ transport: ScriptedTransport) throws -> GooglePlayClient {
        let credentials = try GooglePlayCredentials(keyFile: Fixtures.keyFile(), packageNames: Self.package)
        let tokens = GooglePlayTokenSource(
            credentials: credentials,
            transport: transport,
            now: { [clock] in clock.now }
        )
        return GooglePlayClient(tokens: tokens, transport: transport)
    }

    private func form(_ request: URLRequest) throws -> [String: String] {
        let body = try #require(request.httpBody)
        let text = try #require(String(bytes: body, encoding: .utf8))
        var result: [String: String] = [:]
        for pair in text.split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            result[parts[0]] = parts.count > 1 ? parts[1].removingPercentEncoding : ""
        }
        return result
    }

    private func json(_ part: Substring) throws -> [String: Any] {
        var text = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        let data = try #require(Data(base64Encoded: text))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func theAssertionIsASignedJWTForTheAndroidPublisherAndStorageReadScopes() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport, [Self.package: []])
        _ = try await client(transport).reviews(packageName: Self.package, max: 10)

        let request = try #require(transport.requests.first)
        #expect(request.url?.absoluteString == Fixtures.tokenURI)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/x-www-form-urlencoded")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let fields = try form(request)
        #expect(fields["grant_type"] == "urn:ietf:params:oauth:grant-type:jwt-bearer")
        let jwt = try #require(fields["assertion"]).split(separator: ".")
        #expect(jwt.count == 3)
        #expect(try json(jwt[0]) as NSDictionary == ["alg": "RS256", "typ": "JWT"] as NSDictionary)
        let issued = Int(clock.now.timeIntervalSince1970)
        #expect(try json(jwt[1]) as NSDictionary == [
            "iss": Fixtures.email,
            "scope": "https://www.googleapis.com/auth/androidpublisher "
                + "https://www.googleapis.com/auth/devstorage.read_only",
            "aud": Fixtures.tokenURI, "iat": issued, "exp": issued + 3600
        ] as NSDictionary)
        var signature = String(jwt[2]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        signature += String(repeating: "=", count: (4 - signature.count % 4) % 4)
        let verified = try SecKeyVerifySignature(
            Fixtures.publicKey, .rsaSignatureMessagePKCS1v15SHA256, Data("\(jwt[0]).\(jwt[1])".utf8) as CFData,
            #require(Data(base64Encoded: signature)) as CFData, nil
        )
        #expect(verified)

        let list = try #require(transport.requests.last)
        #expect(list.value(forHTTPHeaderField: "Authorization") == "Bearer \(Fixtures.accessToken)")
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func theTokenIsReusedUntilAMinuteBeforeItExpires() async throws {
        let transport = ScriptedTransport()
        let client = try client(transport)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody(expiresIn: 600))
        for _ in 0 ..< 3 {
            transport.enqueue(path: Fixtures.reviewsPath(Self.package), body: Fixtures.page([]))
        }
        _ = try await client.reviews(packageName: Self.package, max: 1)
        clock.advance(minutes: 8.9)
        _ = try await client.reviews(packageName: Self.package, max: 1)
        #expect(SyncTestSupport.count(transport, path: Fixtures.tokenPath) == 1)
        clock.advance(minutes: 0.2)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        _ = try await client.reviews(packageName: Self.package, max: 1)
        #expect(SyncTestSupport.count(transport, path: Fixtures.tokenPath) == 2)
    }

    @Test func tokenFailuresMapToFixedErrors() async throws {
        let cases: [(Int, SourceError)] = [
            (400, .unauthorized), (401, .unauthorized), (403, .forbidden), (429, .rateLimited(retryAfter: nil)),
            (500, .http(status: 500, code: nil)), (200, .badResponse)
        ]
        for (status, expected) in cases {
            let transport = ScriptedTransport()
            let body = status == 200 ? Data("{\"access_token\":\"\"}".utf8) : Data("{\"error\":\"secret detail\"}".utf8)
            transport.enqueue(path: Fixtures.tokenPath, status: status, body: body)
            await #expect(throws: expected) {
                _ = try await client(transport).reviews(packageName: Self.package, max: 1)
            }
            #expect(SyncTestSupport.count(transport, path: Fixtures.reviewsPath(Self.package)) == 0)
        }
    }

    @Test func reviewsArePagedWithTheTokenAndCapped() async throws {
        let transport = ScriptedTransport()
        let path = Fixtures.reviewsPath(Self.package)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: path, body: Fixtures.page([Fixtures.review("r1"), Fixtures.review("r2")], next: "p2"))
        transport.enqueue(path: path, query: ["token": "p2"], body: Fixtures.page([Fixtures.review("r3")], next: "p3"))
        let reviews = try await client(transport).reviews(packageName: Self.package, max: 3)
        #expect(reviews.map(\.id) == ["r1", "r2", "r3"])
        let pages = transport.requests.filter { $0.url?.path == path }
        #expect(pages.count == 2)
        #expect(pages.allSatisfy { $0.url?.query?.contains("maxResults=3") == true })
        #expect(pages.first?.url?.query?.contains("token=") == false)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aRepeatedPageTokenIsABadResponse() async throws {
        let transport = ScriptedTransport()
        let path = Fixtures.reviewsPath(Self.package)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: path, body: Fixtures.page([Fixtures.review("r1")], next: "loop"))
        transport.enqueue(path: path, body: Fixtures.page([Fixtures.review("r2")], next: "loop"))
        await #expect(throws: SourceError.badResponse) {
            _ = try await client(transport).reviews(packageName: Self.package, max: 100)
        }
    }

    @Test func aReviewIsReadFromItsComments() async throws {
        let transport = ScriptedTransport()
        var comment = GooglePlayFixtures.Comment(stars: 2, text: "\tSlow to open. ", seconds: 1_796_032_800)
        comment.reply = "Thanks, fixed in 2.2."
        let noLanguage = GooglePlayFixtures.Comment(language: nil, version: nil)
        Fixtures.scriptSync(
            transport,
            [Self.package: [Fixtures.review("r1", comment), Fixtures.review("r2", noLanguage)]]
        )
        let reviews = try await client(transport).reviews(packageName: Self.package, max: 10)
        #expect(reviews.first == GooglePlayReview(
            id: "r1", author: "Sample Reviewer", stars: 2, title: nil, text: "Slow to open.",
            date: Date(timeIntervalSince1970: 1_796_032_800), language: "en", version: "2.1.0",
            reply: GooglePlayReply(text: "Thanks, fixed in 2.2.", date: Date(timeIntervalSince1970: 1_796_036_400))
        ))
        #expect(reviews.last?.language == nil)
        #expect(reviews.last?.version == nil)
        #expect(reviews.last?.reply == nil)
    }

    @Test func aTitleBeforeATabIsTheTitle() {
        #expect(GooglePlayClient.titleAndBody("Great app\tUse it daily. ") == ("Great app", "Use it daily."))
        #expect(GooglePlayClient.titleAndBody("No title here") == (nil, "No title here"))
        #expect(GooglePlayClient.titleAndBody(" \tBody\twith a tab") == (nil, "Body\twith a tab"))
    }

    @Test func aReviewWithoutRatingOrDateIsABadResponse() async throws {
        for broken in [GooglePlayFixtures.Comment(stars: 0), GooglePlayFixtures.Comment(seconds: "soon")] {
            let transport = ScriptedTransport()
            Fixtures.scriptSync(transport, [Self.package: [Fixtures.review("r1", broken)]])
            await #expect(throws: SourceError.badResponse) {
                _ = try await client(transport).reviews(packageName: Self.package, max: 10)
            }
        }
    }

    @Test func listFailuresCarryNoBody() async throws {
        let cases: [(Int, SourceError)] = [
            (401, .unauthorized), (403, .forbidden), (404, .http(status: 404, code: nil)),
            (429, .rateLimited(retryAfter: 120))
        ]
        for (status, expected) in cases {
            let transport = ScriptedTransport()
            transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
            transport.enqueue(path: Fixtures.reviewsPath(Self.package), status: status, headers: ["Retry-After": "120"],
                              body: Data("{\"error\":{\"message\":\"secret detail\"}}".utf8))
            await #expect(throws: expected) {
                _ = try await client(transport).reviews(packageName: Self.package, max: 1)
            }
        }
    }

    @Test func aReplyIsOnePostToTheReviewsReplyPath() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        let path = "/androidpublisher/v3/applications/\(Self.package)/reviews/gp:AOqp-x/1:reply"
        transport.enqueue(path: path, body: Fixtures.data(["result": ["replyText": "Thanks"]]))
        try await client(transport).reply(packageName: Self.package, reviewID: "gp:AOqp-x/1", text: "Thanks")

        let request = try #require(transport.requests.last)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString
            == "https://androidpublisher.googleapis.com/androidpublisher/v3/applications/com.example.app/reviews/"
            + "gp%3AAOqp-x%2F1:reply")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? NSDictionary
        #expect(body == ["replyText": "Thanks"] as NSDictionary)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aPackageNameThatIsNotOneSendsNothing() async throws {
        let transport = ScriptedTransport()
        await #expect(throws: SourceError.badResponse) {
            _ = try await client(transport).reviews(packageName: "com.example/../x", max: 1)
        }
        await #expect(throws: SourceError.badResponse) {
            try await client(transport).reply(packageName: "com.example.app", reviewID: "", text: "x")
        }
        #expect(transport.requests.isEmpty)
    }
}
