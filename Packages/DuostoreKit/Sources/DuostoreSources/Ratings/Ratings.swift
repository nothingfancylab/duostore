import DuostoreCore
import Foundation

/// One app's App Store rating over the storefronts asked: the storefront averages weighted by their
/// rating counts. All versions count.
public struct AppRating: Equatable, Codable, Sendable {
    public let average: Double
    public let count: Int
    /// Two-letter codes of the storefronts that have ratings for the app, in the order they were asked.
    public let storefronts: [String]

    public init(average: Double, count: Int, storefronts: [String]) {
        self.average = average
        self.count = count
        self.storefronts = storefronts
    }
}

/// What one ratings fetch gave. An app with no rating in any storefront asked is not in `apps`.
public struct StoreRatings: Equatable, Codable, Sendable {
    /// Two-letter codes of the storefronts asked, in order.
    public let storefronts: [String]
    public let apps: [AppID: AppRating]

    public init(storefronts: [String], apps: [AppID: AppRating]) {
        self.storefronts = storefronts
        self.apps = apps
    }
}

/// One storefront's average and count for one app.
struct StorefrontRating: Equatable {
    let storefront: String
    let average: Double
    let count: Int
}

/// The public lookup's answer. Unknown keys are ignored; a result without a usable id, average or
/// count gives no rating.
struct LookupResponse: Decodable {
    let results: [LookupResult]
}

struct LookupResult: Decodable {
    let trackId: Int?
    let averageUserRating: Double?
    let userRatingCount: Int?

    private enum CodingKeys: String, CodingKey {
        case trackId, averageUserRating, userRatingCount
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackId = try? container.decodeIfPresent(Int.self, forKey: .trackId)
        averageUserRating = try? container.decodeIfPresent(Double.self, forKey: .averageUserRating)
        userRatingCount = try? container.decodeIfPresent(Int.self, forKey: .userRatingCount)
    }
}

extension StoreRatings {
    /// Ratings per app id from one storefront's answers. Only ids that were asked for, with a positive
    /// count and an average between 0 and 5.
    static func decode(_ data: Data, asked: Set<String>, storefront: String) throws -> [String: StorefrontRating] {
        let response: LookupResponse
        do {
            response = try JSONDecoder().decode(LookupResponse.self, from: data)
        } catch {
            throw SourceError.badResponse
        }
        var result: [String: StorefrontRating] = [:]
        for item in response.results {
            guard let id = item.trackId.map(String.init), asked.contains(id),
                  let average = item.averageUserRating, average.isFinite, (0 ... 5).contains(average),
                  let count = item.userRatingCount, count > 0
            else { continue }
            result[id] = StorefrontRating(storefront: storefront, average: average, count: count)
        }
        return result
    }

    /// Each app's storefront ratings joined into one, weighted by count.
    static func combine(_ perApp: [AppID: [StorefrontRating]], storefronts: [String]) -> StoreRatings {
        var apps: [AppID: AppRating] = [:]
        for (app, ratings) in perApp {
            let count = ratings.reduce(0) { $0 + $1.count }
            guard count > 0 else { continue }
            let sum = ratings.reduce(0.0) { $0 + $1.average * Double($1.count) }
            apps[app] = AppRating(average: sum / Double(count), count: count, storefronts: ratings.map(\.storefront))
        }
        return StoreRatings(storefronts: storefronts, apps: apps)
    }

    /// The storefronts to ask: the countries with the most units sold in the last 62 days, then the Mac's
    /// region, 12 at most. The region is always kept: it takes the 12th place when sales fill the list.
    static func storefronts(sales: [SalesEntry], region: String?, now: Date) -> [String] {
        let since = now.addingTimeInterval(-AppRatings.salesWindow)
        var units: [String: Decimal] = [:]
        for entry in sales where entry.day >= since {
            guard let code = code(entry.country) else { continue }
            units[code, default: 0] += entry.units
        }
        let ranked = units.filter { $0.value > 0 }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .map(\.key)
        let cap = AppRatings.maxStorefronts
        guard let region = region.flatMap(code) else { return Array(ranked.prefix(cap)) }
        let top = Array(ranked.prefix(cap))
        return top.contains(region) ? top : Array(ranked.prefix(cap - 1)) + [region]
    }

    /// Two ASCII letters, upper-cased; nil for anything else (such as the region "001").
    static func code(_ text: String) -> String? {
        let upper = text.uppercased()
        guard upper.count == 2, upper.unicodeScalars.allSatisfy({ ("A" ... "Z").contains($0) }) else { return nil }
        return upper
    }
}
