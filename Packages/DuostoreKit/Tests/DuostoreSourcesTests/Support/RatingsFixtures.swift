import Foundation

/// Hand-written answers in the layout of Apple's public lookup, with invented ids and values.
enum RatingsFixtures {
    static let path = "/lookup"

    /// One result; nil leaves the key out, as for an app without ratings.
    struct Result {
        let id: Int
        var average: Double?
        var count: Int?
    }

    static func lookup(_ results: [Result]) -> Data {
        let items = results.map { result -> [String: Any] in
            var item: [String: Any] = [
                "trackId": result.id, "wrapperType": "software", "kind": "software",
                "trackName": "Invented App", "price": 0
            ]
            item["averageUserRating"] = result.average
            item["userRatingCount"] = result.count
            return item
        }
        let body: [String: Any] = ["resultCount": items.count, "results": items]
        return (try? JSONSerialization.data(withJSONObject: body)) ?? Data()
    }
}
