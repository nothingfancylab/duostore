import CryptoKit
@testable import DuostoreSources
import Foundation
import Testing

struct ASCClientTests {
    private func query(_ request: URLRequest) -> [String: String] {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
    }

    // MARK: apps

    @Test func appsSendsBearerTokenAndLimitAndFollowsNext() async throws {
        let transport = ScriptedTransport()
        let next = ASCFixtures.nextURL(path: "/v1/apps", cursor: "page2")
        transport.enqueue(path: "/v1/apps", query: ["limit": "200"],
                          body: ASCFixtures.appsPage([ASCFixtures.plumeroot, ASCFixtures.nimblefig], next: next))
        transport.enqueue(path: "/v1/apps", query: ["cursor": "page2"],
                          body: ASCFixtures.appsPage([ASCFixtures.kilnTimer]))
        let signer = try ASCTestSupport.makeSigner()
        let apps = try await ASCTestSupport.makeClient(transport, signer: signer).apps()
        #expect(apps == [
            ASCApp(id: "6400000001", name: "Plumeroot", bundleID: "example.plumeroot", sku: "sku-6400000001"),
            ASCApp(id: "6400000002", name: "Nimblefig", bundleID: "example.nimblefig", sku: "sku-6400000002"),
            ASCApp(id: "6400000003", name: "Kiln Timer", bundleID: "example.kilntimer", sku: "sku-6400000003")
        ])
        let requests = transport.requests
        #expect(requests.count == 2)
        #expect(query(requests[0])["limit"] == "200")
        let header = try #require(requests[0].value(forHTTPHeaderField: "Authorization"))
        #expect(try await header == "Bearer " + signer.token())
        #expect(header.dropFirst(7).split(separator: ".").count == 3)
        // The next page is signed too, and its URL is used as given.
        #expect(requests[1].value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
        #expect(requests[1].url?.absoluteString == next)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func zeroItemPagesReturnEmptyArrays() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([]))
        transport.enqueue(path: "/v1/apps/6400000001/appStoreVersions", body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: "/v1/apps/6400000001/customerReviews", body: ASCFixtures.reviewsPage(0 ..< 0))
        let client = try ASCTestSupport.makeClient(transport)
        #expect(try await client.apps().isEmpty)
        #expect(try await client.versions(appID: "6400000001").isEmpty)
        #expect(try await client.reviews(appID: "6400000001", max: 1000).isEmpty)
    }

    // MARK: versions

    @Test func versionsDecodeAppVersionStateAndIgnoreAppStoreState() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(
            path: "/v1/apps/6400000001/appStoreVersions",
            body: ASCFixtures.versionsPage([
                .init(
                    id: "v2",
                    versionString: "2.4.1",
                    state: "WAITING_FOR_REVIEW",
                    createdDate: "2026-11-28T08:30:00-07:00"
                ),
                .init(id: "v1", versionString: "2.4", platform: "MAC_OS", state: "READY_FOR_DISTRIBUTION",
                      createdDate: "2026-10-01T10:00:00.250Z")
            ], legacy: "SOMETHING_ELSE")
        )
        let versions = try await ASCTestSupport.makeClient(transport).versions(appID: "6400000001")
        #expect(versions.map(\.state) == ["WAITING_FOR_REVIEW", "READY_FOR_DISTRIBUTION"])
        #expect(versions.map(\.versionString) == ["2.4.1", "2.4"])
        #expect(versions.map(\.platform) == ["IOS", "MAC_OS"])
        #expect(versions[0].createdDate == Date(timeIntervalSince1970: 1_795_879_800))
        #expect(versions[1].createdDate == Date(timeIntervalSince1970: 1_790_848_800.25))
        #expect(query(transport.requests[0])["limit"] == "200")
    }

    // MARK: reviews

    @Test func reviewsRequestSortIncludeAndLimitAndJoinResponses() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(
            path: "/v1/apps/6400000001/customerReviews",
            body: ASCFixtures.reviewsPage(0 ..< 4, responses: [1], pendingResponses: [3])
        )
        let reviews = try await ASCTestSupport.makeClient(transport).reviews(appID: "6400000001", max: 1000)
        let request = try #require(transport.requests.first)
        #expect(query(request)["sort"] == "-createdDate")
        #expect(query(request)["include"] == "response")
        #expect(query(request)["limit"] == "200")
        #expect(reviews.map(\.id) == ["review-0", "review-1", "review-2", "review-3"])
        #expect(reviews[0].response == nil)
        #expect(reviews[2].response == nil)
        let published = try #require(reviews[1].response)
        #expect(published == ASCReviewResponse(
            id: "response-1", body: "Thank you, reader 1.",
            lastModified: Date(timeIntervalSince1970: 1_796_029_200), isPublished: true
        ))
        #expect(try #require(reviews[3].response).isPublished == false)
        #expect(reviews[0].nickname == "reader0")
        #expect(reviews[0].title == "Title 0")
        #expect(reviews[0].body == "Review body number 0.")
        #expect(reviews[0].territory == "USA")
        #expect(reviews[1].territory == "TUR")
        #expect(reviews[1].rating == 2)
        #expect(reviews[0].createdDate > reviews[1].createdDate)
    }

    @Test func reviewsStopAtMaxAndNeverRequestTheThirdPage() async throws {
        let transport = ScriptedTransport()
        let path = "/v1/apps/6400000001/customerReviews"
        transport.enqueue(path: path, query: ["limit": "200"],
                          body: ASCFixtures.reviewsPage(0 ..< 200, next: ASCFixtures.nextURL(path: path, cursor: "p2")))
        transport.enqueue(path: path, query: ["cursor": "p2"],
                          body: ASCFixtures.reviewsPage(
                              200 ..< 400,
                              next: ASCFixtures.nextURL(path: path, cursor: "p3")
                          ))
        transport.enqueue(path: path, query: ["cursor": "p3"], body: ASCFixtures.reviewsPage(400 ..< 500))
        let reviews = try await ASCTestSupport.makeClient(transport).reviews(appID: "6400000001", max: 250)
        #expect(reviews.count == 250)
        #expect(reviews.last?.id == "review-249")
        #expect(transport.requests.count == 2)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func reviewsWithNonPositiveMaxMakeNoRequest() async throws {
        let transport = ScriptedTransport()
        #expect(try await ASCTestSupport.makeClient(transport).reviews(appID: "6400000001", max: 0).isEmpty)
        #expect(transport.requests.isEmpty)
    }

    // MARK: errors

    private func failure(status: Int, body: Data = Data()) async -> SourceError? {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", status: status, body: body)
        do {
            _ = try await ASCTestSupport.makeClient(transport).apps()
            return nil
        } catch {
            #expect(!String(describing: error).contains(ASCFixtures.errorDetail))
            #expect(!String(reflecting: error).contains(ASCFixtures.errorDetail))
            return error as? SourceError
        }
    }

    @Test func statusCodesMapToSourceErrors() async {
        #expect(await failure(status: 401, body: ASCFixtures.errorBody(status: "401", code: "NOT_AUTHORIZED")) ==
            .unauthorized)
        #expect(await failure(status: 403, body: ASCFixtures.errorBody(status: "403", code: "FORBIDDEN_ERROR")) ==
            .forbidden)
        #expect(await failure(status: 429, body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT")) ==
            .rateLimited(retryAfter: nil))
        #expect(await failure(status: 500, body: ASCFixtures.errorBody(status: "500", code: "UNEXPECTED_ERROR"))
            == .http(status: 500, code: "UNEXPECTED_ERROR"))
        #expect(await failure(status: 502, body: Data("<html>gateway</html>".utf8)) == .http(status: 502, code: nil))
    }

    @Test func successBodyThatDoesNotDecodeIsBadResponse() async {
        #expect(await failure(status: 200, body: ASCFixtures.data([String: Any]())) == .badResponse)
        #expect(await failure(status: 200, body: Data("not json".utf8)) == .badResponse)
    }

    @Test func unreadableDateIsBadResponse() async {
        let body = ASCFixtures.versionsPage([.init(
            id: "v",
            versionString: "1.0",
            state: "READY_FOR_DISTRIBUTION",
            createdDate: "yesterday"
        )])
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps/6400000001/appStoreVersions", body: body)
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).versions(appID: "6400000001")
        }
    }

    @Test func midPagingFailureThrowsInsteadOfReturningPartialData() async throws {
        let transport = ScriptedTransport()
        let next = ASCFixtures.nextURL(path: "/v1/apps", cursor: "page2")
        transport.enqueue(
            path: "/v1/apps",
            query: ["limit": "200"],
            body: ASCFixtures.appsPage([ASCFixtures.plumeroot], next: next)
        )
        transport.enqueue(path: "/v1/apps", query: ["cursor": "page2"], status: 429,
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT"))
        await #expect(throws: SourceError.rateLimited(retryAfter: nil)) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
    }

    @Test(arguments: [
        ("120", 120.0), (" 30 ", 30.0), ("0", 0.0), ("-5", nil), ("Wed, 02 Dec 2026 10:00:00 GMT", nil),
        ("999999999", nil), ("1e3", nil)
    ] as [(String, TimeInterval?)])
    func retryAfterIsReadAsWholeSeconds(header: String, expected: TimeInterval?) async {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", status: 429, headers: ["Retry-After": header],
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT"))
        await #expect(throws: SourceError.rateLimited(retryAfter: expected)) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
    }
}
