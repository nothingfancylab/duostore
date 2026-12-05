@testable import DuostoreSources
import Foundation
import Testing

struct ASCClientPagingTests {
    // MARK: paging safety

    @Test func nextOnAnotherHostIsRefusedWithoutSendingAnything() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(
            [ASCFixtures.plumeroot], next: "https://elsewhere.example/v1/apps?cursor=x"
        ))
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
        #expect(transport.requests.count == 1)
    }

    @Test func plainHTTPNextOnTheRightHostIsRefused() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(
            [ASCFixtures.plumeroot], next: "http://api.appstoreconnect.apple.com/v1/apps?cursor=x"
        ))
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
        #expect(transport.requests.count == 1)
    }

    @Test func nextOnAnotherPortIsRefused() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(
            [ASCFixtures.plumeroot], next: "https://api.appstoreconnect.apple.com:8443/v1/apps?cursor=x"
        ))
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
        #expect(transport.requests.count == 1)
    }

    @Test func selfReferencingNextFailsInsteadOfLooping() async throws {
        let transport = ScriptedTransport()
        let own = "\(ASCFixtures.base)/v1/apps?limit=200"
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([ASCFixtures.plumeroot], next: own))
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
        #expect(transport.requests.count == 1)
    }

    @Test func reachingThePageCapWithMorePagesFails() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", query: ["limit": "200"], body: ASCFixtures.appsPage(
            [ASCFixtures.plumeroot], next: ASCFixtures.nextURL(path: "/v1/apps", cursor: "c1")
        ))
        for index in 1 ... 120 {
            transport.enqueue(path: "/v1/apps", query: ["cursor": "c\(index)"], body: ASCFixtures.appsPage(
                [ASCFixtures.plumeroot], next: ASCFixtures.nextURL(path: "/v1/apps", cursor: "c\(index + 1)")
            ))
        }
        await #expect(throws: SourceError.badResponse) {
            _ = try await ASCTestSupport.makeClient(transport).apps()
        }
        #expect(transport.requests.count == 100)
    }

    // MARK: app ids

    @Test(arguments: ["", "12/../x", "12a", "١٢", "1 2"])
    func badAppIDsFailBeforeAnyRequest(appID: String) async throws {
        let transport = ScriptedTransport()
        let client = try ASCTestSupport.makeClient(transport)
        await #expect(throws: SourceError.badResponse) { _ = try await client.versions(appID: appID) }
        await #expect(throws: SourceError.badResponse) { _ = try await client.reviews(appID: appID, max: 10) }
        #expect(transport.requests.isEmpty)
    }

    // MARK: review decoding edge cases

    private typealias JSON = [String: Any]

    private func reviewItem(_ index: Int, attributes: JSON? = nil, relationships: Any? = nil) -> JSON {
        var item: [String: Any] = [
            "type": "customerReviews", "id": "review-\(index)",
            "attributes": attributes ?? [
                "rating": 4, "body": "Fine.", "reviewerNickname": "reader", "createdDate": "2026-11-01T10:00:00Z",
                "territory": "USA"
            ]
        ]
        if let relationships {
            item["relationships"] = relationships
        }
        return item
    }

    private func reviews(items: [[String: Any]], included: [[String: Any]] = []) async throws -> [ASCReview] {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps/6400000001/customerReviews",
                          body: ASCFixtures.page(data: items, included: included))
        return try await ASCTestSupport.makeClient(transport).reviews(appID: "6400000001", max: 10)
    }

    @Test func titleNullOrAbsentIsNilAndMissingRelationshipsMeansNoResponse() async throws {
        let withNull: [String: Any] = [
            "rating": 4, "title": NSNull(), "body": "x", "reviewerNickname": "r",
            "createdDate": "2026-11-01T10:00:00Z", "territory": "USA"
        ]
        let result = try await reviews(items: [reviewItem(1, attributes: withNull), reviewItem(2)])
        #expect(result.map(\.title) == [nil, nil])
        #expect(result.map(\.response) == [nil, nil])
    }

    @Test func includedResponseWithoutAReviewIsIgnored() async throws {
        let orphan: [String: Any] = [
            "type": "customerReviewResponses", "id": "response-orphan",
            "attributes": ["responseBody": "Hello.", "lastModifiedDate": "2026-11-30T09:00:00Z", "state": "PUBLISHED"]
        ]
        let result = try await reviews(items: [reviewItem(1)], included: [orphan])
        #expect(result.count == 1)
        #expect(result[0].response == nil)
    }

    @Test func brokenIncludedResponseIsSkippedNotFatal() async throws {
        let reference: [String: Any] = ["response": ["data": ["type": "customerReviewResponses", "id": "r1"]]]
        let reference2: [String: Any] = ["response": ["data": ["type": "customerReviewResponses", "id": "r2"]]]
        let noBody: [String: Any] = [
            "type": "customerReviewResponses", "id": "r1",
            "attributes": ["lastModifiedDate": "2026-11-30T09:00:00Z", "state": "PUBLISHED"]
        ]
        let badDate: [String: Any] = [
            "type": "customerReviewResponses", "id": "r2",
            "attributes": ["responseBody": "Hi.", "lastModifiedDate": "soon", "state": "PUBLISHED"]
        ]
        let result = try await reviews(
            items: [reviewItem(1, relationships: reference), reviewItem(2, relationships: reference2)],
            included: [noBody, badDate]
        )
        #expect(result.count == 2)
        #expect(result.map(\.response) == [nil, nil])
    }

    @Test func reviewWithoutRatingOrCreatedDateFailsThePage() async throws {
        let noRating: [String: Any] = ["body": "x", "createdDate": "2026-11-01T10:00:00Z"]
        let noDate: [String: Any] = ["rating": 3, "body": "x"]
        await #expect(throws: SourceError.badResponse) { _ = try await reviews(items: [reviewItem(
            1,
            attributes: noRating
        )]) }
        await #expect(throws: SourceError.badResponse) { _ = try await reviews(items: [reviewItem(
            1,
            attributes: noDate
        )]) }
    }
}
