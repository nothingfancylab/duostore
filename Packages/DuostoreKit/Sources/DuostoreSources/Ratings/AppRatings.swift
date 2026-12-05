import DuostoreCore
import Foundation
import os

/// The App Store ratings of the connected apps, from Apple's public lookup. One request per storefront
/// with every app id in it, asked one after the other; fetched at most once every 12 hours for the same
/// apps, also across launches: the ratings and their fetch time are kept in the stored App Store Connect
/// snapshot. The request is a plain GET with no header but `Accept`, carrying only the apps' public ids and
/// a country code. A failed fetch keeps the last good ratings and is tried again on the next call.
public actor AppRatings {
    public static let maxAge: TimeInterval = 12 * 60 * 60
    static let maxStorefronts = 12
    static let idsPerRequest = 50
    /// Sales of this many days choose the storefronts.
    static let salesWindow: TimeInterval = 62 * 24 * 60 * 60
    static let host = "itunes.apple.com"

    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private let region: String?
    private var latest: StoreRatings?
    private var fetchedAt: Date?
    private var fetchedFor: Set<AppID> = []
    private let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "ratings")

    /// `region` is the Mac's region code, such as "TR"; anything but two letters is ignored.
    public init(transport: any HTTPTransport, now: @escaping @Sendable () -> Date, region: String?) {
        self.transport = transport
        self.now = now
        self.region = region
    }

    /// The last good ratings of `apps`, fetched first when there are none, they are 12 hours old or the
    /// apps changed. Nil until a fetch succeeded, and when there is no storefront to ask.
    public func current(apps: [AppID], sales: [SalesEntry]) async -> StoreRatings? {
        let ids = apps.filter { !$0.rawValue.isEmpty && $0.rawValue.allSatisfy(\.isASCIIDigit) }
        let wanted = Set(ids)
        if wanted != fetchedFor {
            latest = nil
            fetchedAt = nil
        }
        if let fetchedAt, now().timeIntervalSince(fetchedAt) < Self.maxAge {
            return latest
        }
        let storefronts = StoreRatings.storefronts(sales: sales, region: region, now: now())
        guard !ids.isEmpty else {
            // Nothing to ask; not a fetch, so the next call with apps asks at once.
            return storefronts.isEmpty ? nil : StoreRatings(storefronts: storefronts, apps: [:])
        }
        guard !storefronts.isEmpty else { return latest }
        do {
            latest = try await fetch(ids, storefronts: storefronts)
            fetchedAt = now()
            fetchedFor = wanted
            log.info("ratings: fetched")
        } catch {
            // The case only: no status text or body reaches the log.
            log.error("ratings: fetch failed (\(String(describing: type(of: error)), privacy: .public))")
        }
        return latest
    }

    /// The last good ratings, when and for which apps they were fetched; nil before a fetch succeeded.
    public func stored() -> StoredRatings? {
        guard let latest, let fetchedAt else { return nil }
        return StoredRatings(ratings: latest, fetchedAt: fetchedAt, apps: fetchedFor)
    }

    /// Starts from ratings an earlier launch fetched, unless newer ones are in hand.
    public func restore(_ stored: StoredRatings) {
        guard stored.fetchedAt > fetchedAt ?? .distantPast else { return }
        latest = stored.ratings
        fetchedAt = stored.fetchedAt
        fetchedFor = stored.apps
    }

    private func fetch(_ ids: [AppID], storefronts: [String]) async throws -> StoreRatings {
        var perApp: [AppID: [StorefrontRating]] = [:]
        for storefront in storefronts {
            for start in stride(from: 0, to: ids.count, by: Self.idsPerRequest) {
                let chunk = Array(ids[start ..< min(start + Self.idsPerRequest, ids.count)])
                for (id, rating) in try await lookup(chunk, storefront: storefront) {
                    perApp[AppID(rawValue: id), default: []].append(rating)
                }
            }
        }
        return StoreRatings.combine(perApp, storefronts: storefronts)
    }

    /// One storefront's ratings for `ids`. A 400 is read as a storefront that does not exist: no ratings.
    private func lookup(_ ids: [AppID], storefront: String) async throws -> [String: StorefrontRating] {
        guard let url = Self.url(ids, storefront: storefront) else { throw SourceError.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
        if response.statusCode == 400 {
            return [:]
        }
        guard response.statusCode == 200 else { throw SourceError.http(status: response.statusCode, code: nil) }
        return try StoreRatings.decode(data, asked: Set(ids.map(\.rawValue)), storefront: storefront)
    }

    static func url(_ ids: [AppID], storefront: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/lookup"
        components.queryItems = [
            URLQueryItem(name: "id", value: ids.map(\.rawValue).joined(separator: ",")),
            URLQueryItem(name: "country", value: storefront.lowercased())
        ]
        return components.url
    }
}

private extension Character {
    var isASCIIDigit: Bool {
        isASCII && isNumber
    }
}
