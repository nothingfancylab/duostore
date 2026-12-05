import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Reading App Store ratings from the public lookup: one plain request per storefront, the storefronts
/// chosen from sales, at most every 12 hours, the last good ratings kept.
struct AppRatingsTests {
    private let clock = TestClock()
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")

    private func make(_ transport: ScriptedTransport, region: String? = "US") -> AppRatings {
        AppRatings(transport: transport, now: { [clock] in clock.now }, region: region)
    }

    private func sale(_ country: String, units: Decimal, daysAgo: Double = 3) -> SalesEntry {
        SalesEntry(day: clock.now.addingTimeInterval(-daysAgo * 86400), app: Self.first, country: country,
                   kind: .download, units: units, proceeds: 0, currency: "USD")
    }

    private static func query(_ country: String) -> [String: String] {
        ["country": country]
    }

    // MARK: - Decoding

    @Test func missingRatingKeysGiveNoRatingAndUnknownKeysAreIgnored() throws {
        let data = RatingsFixtures.lookup([
            .init(id: 6_400_000_001, average: 4.5, count: 20),
            .init(id: 6_400_000_002, average: nil, count: nil),
            .init(id: 6_400_000_003, average: 4.0, count: 0),
            // Not asked for.
            .init(id: 6_499_999_999, average: 3.0, count: 9)
        ])
        let asked: Set = ["6400000001", "6400000002", "6400000003"]
        let ratings = try StoreRatings.decode(data, asked: asked, storefront: "US")
        #expect(ratings == ["6400000001": StorefrontRating(storefront: "US", average: 4.5, count: 20)])
    }

    @Test func noResultsIsNoRatingAndABodyWithoutResultsIsRefused() throws {
        #expect(try StoreRatings.decode(RatingsFixtures.lookup([]), asked: ["1"], storefront: "US").isEmpty)
        #expect(throws: SourceError.badResponse) {
            try StoreRatings.decode(Data("{\"resultCount\":0}".utf8), asked: ["1"], storefront: "US")
        }
        #expect(throws: SourceError.badResponse) {
            try StoreRatings.decode(Data("not json".utf8), asked: ["1"], storefront: "US")
        }
    }

    // MARK: - Requests

    @Test func oneRequestPerStorefrontWithEveryIdAndNothingElse() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, query: Self.query("us"), body: RatingsFixtures.lookup([]))
        _ = await make(transport).current(apps: [Self.first, Self.second], sales: [])
        let request = try #require(transport.requests.first)
        #expect(transport.requests.count == 1)
        let url = try #require(request.url)
        #expect(url.host == "itunes.apple.com")
        #expect(url.scheme == "https")
        #expect(url.path == "/lookup")
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items == [URLQueryItem(name: "id", value: "6400000001,6400000002"),
                          URLQueryItem(name: "country", value: "us")])
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.allHTTPHeaderFields == ["Accept": "application/json"])
    }

    @Test func idsAreAskedInChunksOfFifty() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([]))
        transport.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([]))
        let apps = (1 ... 51).map { AppID(rawValue: "64000\(1000 + $0)") }
        _ = await make(transport).current(apps: apps, sales: [])
        let counts = transport.requests.map { request in
            URLComponents(url: request.url ?? URL(fileURLWithPath: "/"), resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "id" }?.value?.split(separator: ",").count
        }
        #expect(counts == [50, 1])
    }

    @Test func anIdThatIsNotPlainDigitsIsNeverSent() async {
        let transport = ScriptedTransport()
        let ratings = await make(transport).current(apps: [AppID(rawValue: "com.example.app")], sales: [])
        #expect(transport.requests.isEmpty)
        #expect(ratings == StoreRatings(storefronts: ["US"], apps: [:]))
    }

    // MARK: - Storefronts

    @Test func storefrontsAreTheBestSellingCountriesThenTheRegion() {
        let sales = [
            sale("TR", units: 5), sale("DE", units: 9), sale("tr", units: 6), sale("FR", units: 0),
            // Older than 62 days.
            sale("JP", units: 100, daysAgo: 63),
            sale("ZZZ", units: 50)
        ]
        #expect(StoreRatings.storefronts(sales: sales, region: "GB", now: clock.now) == ["TR", "DE", "GB"])
        #expect(StoreRatings.storefronts(sales: sales, region: "DE", now: clock.now) == ["TR", "DE"])
        #expect(StoreRatings.storefronts(sales: sales, region: "001", now: clock.now) == ["TR", "DE"])
        #expect(StoreRatings.storefronts(sales: [], region: "us", now: clock.now) == ["US"])
        #expect(StoreRatings.storefronts(sales: [], region: nil, now: clock.now).isEmpty)
    }

    @Test func atMostTwelveStorefrontsAndTheRegionKeepsItsPlace() {
        let codes = ["AA", "AB", "AC", "AD", "AE", "AF", "AG", "AH", "AI", "AJ", "AK", "AL", "AM"]
        let sales = codes.enumerated().map { sale($0.element, units: Decimal(100 - $0.offset)) }
        let withRegion = StoreRatings.storefronts(sales: sales, region: "US", now: clock.now)
        #expect(withRegion == Array(codes.prefix(11)) + ["US"])
        #expect(StoreRatings.storefronts(sales: sales, region: "AC", now: clock.now) == Array(codes.prefix(12)))
        #expect(StoreRatings
            .storefronts(sales: sales, region: "AM", now: clock.now) == Array(codes.prefix(11)) + ["AM"])
    }

    // MARK: - Means, age and failures

    @Test func eachAppIsWeightedByCountOverItsStorefronts() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, query: Self.query("tr"), body: RatingsFixtures.lookup([
            .init(id: 6_400_000_001, average: 5.0, count: 300),
            .init(id: 6_400_000_002, average: nil, count: nil)
        ]))
        transport.enqueue(path: RatingsFixtures.path, query: Self.query("us"), body: RatingsFixtures.lookup([
            .init(id: 6_400_000_001, average: 4.0, count: 100)
        ]))
        let ratings = await make(transport).current(apps: [Self.first, Self.second], sales: [sale("TR", units: 3)])
        #expect(ratings == StoreRatings(storefronts: ["TR", "US"], apps: [
            Self.first: AppRating(average: 4.75, count: 400, storefronts: ["TR", "US"])
        ]))
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func ratingsAreFetchedAtMostEveryTwelveHoursForTheSameApps() async {
        let transport = ScriptedTransport()
        let answer = RatingsFixtures.lookup([.init(id: 6_400_000_001, average: 4.0, count: 2)])
        for _ in 0 ..< 3 {
            transport.enqueue(path: RatingsFixtures.path, body: answer)
        }
        let reader = make(transport)
        let first = await reader.current(apps: [Self.first], sales: [])
        clock.advance(minutes: 11 * 60 + 59)
        #expect(await reader.current(apps: [Self.first], sales: []) == first)
        #expect(transport.requests.count == 1)
        clock.advance(minutes: 1)
        _ = await reader.current(apps: [Self.first], sales: [])
        #expect(transport.requests.count == 2)
        // Another app list is asked for at once.
        _ = await reader.current(apps: [Self.first, Self.second], sales: [])
        #expect(transport.requests.count == 3)
    }

    @Test func aFailedFetchKeepsTheLastGoodRatingsAndTriesAgainNextTime() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([
            .init(id: 6_400_000_001, average: 4.0, count: 2)
        ]))
        transport.enqueue(path: RatingsFixtures.path, status: 503, body: Data())
        transport.enqueue(path: RatingsFixtures.path, body: Data("not json".utf8))
        let reader = make(transport)
        let good = await reader.current(apps: [Self.first], sales: [])
        #expect(good?.apps[Self.first]?.count == 2)
        clock.advance(minutes: 12 * 60)
        #expect(await reader.current(apps: [Self.first], sales: []) == good)
        #expect(await reader.current(apps: [Self.first], sales: []) == good)
        #expect(transport.requests.count == 3)
    }

    @Test func noRatingsUntilAFetchSucceeds() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, status: 500, body: Data())
        #expect(await make(transport).current(apps: [Self.first], sales: []) == nil)
    }

    @Test func aStorefrontTheLookupRefusesHasNoRatings() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: RatingsFixtures.path, query: Self.query("de"), status: 400, body: Data())
        transport.enqueue(path: RatingsFixtures.path, query: Self.query("us"), body: RatingsFixtures.lookup([
            .init(id: 6_400_000_001, average: 3.0, count: 4)
        ]))
        let ratings = await make(transport).current(apps: [Self.first], sales: [sale("DE", units: 1)])
        #expect(ratings?.apps[Self.first] == AppRating(average: 3.0, count: 4, storefronts: ["US"]))
    }
}
