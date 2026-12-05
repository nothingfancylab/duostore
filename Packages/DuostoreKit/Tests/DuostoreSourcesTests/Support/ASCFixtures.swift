import Foundation

/// Hand-written App Store Connect response bodies with invented values. Compose them with
/// `ScriptedTransport.enqueue`.
enum ASCFixtures {
    static let base = "https://api.appstoreconnect.apple.com"
    /// Text that must never show up in a thrown error.
    static let errorDetail = "Detail text that must stay out of errors, 4f2a9c."

    struct App {
        var id: String
        var name: String
        var bundleID: String
    }

    static let plumeroot = App(id: "6400000001", name: "Plumeroot", bundleID: "example.plumeroot")
    static let nimblefig = App(id: "6400000002", name: "Nimblefig", bundleID: "example.nimblefig")
    static let kilnTimer = App(id: "6400000003", name: "Kiln Timer", bundleID: "example.kilntimer")

    struct Version {
        var id: String
        var versionString: String
        var platform: String = "IOS"
        var state: String
        var createdDate: String
    }

    static func data(_ object: Any) -> Data {
        // Fixtures are literals, so a failure here is a bug in the fixture itself.
        // swiftlint:disable:next force_try
        try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    }

    static func page(data items: [[String: Any]], included: [[String: Any]] = [], next: String? = nil) -> Data {
        var links: [String: Any] = ["self": "\(base)/self"]
        if let next {
            links["next"] = next
        }
        var body: [String: Any] = [
            "data": items,
            "links": links,
            "meta": ["paging": ["total": items.count, "limit": 200]]
        ]
        if !included.isEmpty {
            body["included"] = included
        }
        return data(body)
    }

    /// An absolute `links.next` value for `path` with a cursor.
    static func nextURL(path: String, cursor: String, extra: String = "") -> String {
        "\(base)\(path)?cursor=\(cursor)&limit=200\(extra)"
    }

    static func appsPage(_ apps: [App], next: String? = nil) -> Data {
        page(data: apps.map { app in
            [
                "type": "apps", "id": app.id,
                "attributes": [
                    "name": app.name, "bundleId": app.bundleID, "sku": "sku-\(app.id)", "primaryLocale": "en-US"
                ]
            ]
        }, next: next)
    }

    /// Includes the deprecated `appStoreState` so tests can check it is ignored.
    static func versionsPage(_ versions: [Version], legacy: String = "READY_FOR_SALE", next: String? = nil) -> Data {
        page(data: versions.map { version in
            [
                "type": "appStoreVersions", "id": version.id,
                "attributes": [
                    "versionString": version.versionString,
                    "platform": version.platform,
                    "appVersionState": version.state,
                    "appStoreState": legacy,
                    "createdDate": version.createdDate
                ]
            ]
        }, next: next)
    }

    /// Review `index` is newer than review `index + 1`. Ids are `review-<index>`, response ids `response-<index>`.
    static func reviewsPage(
        _ indexes: Range<Int>,
        responses: Set<Int> = [],
        pendingResponses: Set<Int> = [],
        next: String? = nil
    ) -> Data {
        var items: [[String: Any]] = []
        var included: [[String: Any]] = []
        for index in indexes {
            var item: [String: Any] = [
                "type": "customerReviews", "id": "review-\(index)",
                "attributes": [
                    "rating": index % 5 + 1,
                    "title": "Title \(index)",
                    "body": "Review body number \(index).",
                    "reviewerNickname": "reader\(index)",
                    "createdDate": reviewDate(index),
                    "territory": index.isMultiple(of: 2) ? "USA" : "TUR"
                ]
            ]
            let hasResponse = responses.contains(index) || pendingResponses.contains(index)
            item["relationships"] = [
                "response": hasResponse
                    ? ["data": ["type": "customerReviewResponses", "id": "response-\(index)"]]
                    : ["data": NSNull()]
            ]
            items.append(item)
            if hasResponse {
                included.append([
                    "type": "customerReviewResponses", "id": "response-\(index)",
                    "attributes": [
                        "responseBody": "Thank you, reader \(index).",
                        "lastModifiedDate": "2026-11-30T09:00:00.000Z",
                        "state": pendingResponses.contains(index) ? "PENDING_PUBLISH" : "PUBLISHED"
                    ]
                ])
            }
        }
        return page(data: items, included: included, next: next)
    }

    /// ISO 8601 with fractional seconds, one minute apart, newest first for a rising index.
    static func reviewDate(_ index: Int) -> String {
        let base = Date(timeIntervalSince1970: 1_790_000_000)
        let date = base.addingTimeInterval(TimeInterval(-60 * index))
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func errorBody(status: String, code: String) -> Data {
        data(["errors": [["status": status, "code": code, "title": "Invented title", "detail": errorDetail]]])
    }
}
