import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// Sales report days with invented lines, for syncs that read sales.
enum IncrementalFixtures {
    /// The sales days a sync at `now` asks for, oldest first.
    static func salesDays(_ now: Date) -> [Date] {
        UTCDays.days(ASCConnector.salesDayCount, endingAt: UTCDays.start(of: now).addingTimeInterval(-86400))
    }

    /// One report of two downloads of `app` for each of `days`.
    static func scriptSales(_ transport: ScriptedTransport, days: [Date], app: ASCFixtures.App) {
        for day in days {
            let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: day)
            let date = String(format: "%02d/%02d/%04d", parts.month ?? 0, parts.day ?? 0, parts.year ?? 0)
            let line = SalesFixtures.Line(sku: "SKU1", productType: "1", units: "2", date: date, appleID: app.id)
            transport.enqueue(path: SalesFixtures.path, query: ["filter[reportDate]": ASCClient.reportDate(day)],
                              body: SalesFixtures.report([line]))
        }
    }
}

/// What later launches do not ask for again: report days, analytics files, rates and ratings; and the Google
/// Play reviews kept across syncs.
struct SourceSyncIncrementalTests {
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()
    private let snapshots = InMemorySnapshotStore()

    private var now: @Sendable () -> Date {
        { [clock] in clock.now }
    }

    private func launch(_ transport: ScriptedTransport, rates: Bool = false) async -> SourceSync {
        let now = now
        let sync = SourceSync(
            secrets: secrets, transport: transport, now: now,
            exchangeRates: rates ? ExchangeRates(transport: transport, now: now) : nil,
            appRatings: rates ? AppRatings(transport: transport, now: now, region: "US") : nil,
            snapshots: snapshots
        )
        await sync.start()
        await sync.stop()
        return sync
    }

    @Test func aSecondLaunchAsksOnlyForTheMissingSalesDays() async throws {
        var fields = Support.fields()
        fields["vendorNumber"] = "80000001"
        try secrets.save(ASCConnector.secret(from: fields), account: Support.account)
        let apps = Support.apps(1)
        let first = ScriptedTransport()
        Support.scriptSync(first, apps)
        IncrementalFixtures.scriptSales(first, days: IncrementalFixtures.salesDays(clock.now), app: apps[0])
        _ = await launch(first)
        #expect(Support.count(first, path: SalesFixtures.path) == ASCConnector.salesDayCount)

        clock.advance(minutes: 24 * 60)
        let second = ScriptedTransport()
        Support.scriptSync(second, apps)
        let newest = try #require(IncrementalFixtures.salesDays(clock.now).last)
        IncrementalFixtures.scriptSales(second, days: [newest], app: apps[0])
        let sync = await launch(second)
        #expect(Support.count(second, path: SalesFixtures.path) == 1)
        #expect(second.unscriptedRequests.isEmpty)
        let sales = await sync.store.sales(for: .appStoreConnect)
        #expect(sales.count == ASCConnector.salesDayCount)
        #expect(snapshots.load(.appStoreConnect)?.cache?.salesDays.count == ASCConnector.salesDayCount + 1)
    }

    @Test func aSecondLaunchReadsOnlyTheNewAnalyticsFiles() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let app = Support.apps(1)[0]
        func line(_ date: String, _ counts: String) -> AnalyticsFixtures.Line {
            AnalyticsFixtures.Line(date: date, event: "Page view", source: "App Store search", counts: counts,
                                   appID: app.id)
        }
        let firstFiles = [("2026-11-29", [line("2026-11-28", "10")])]
        let scriptedFirst = ScriptedTransport()
        scriptApp(scriptedFirst, app)
        AnalyticsFixtures.scriptLoaded(scriptedFirst, appID: app.id, files: firstFiles)
        _ = await launch(scriptedFirst)
        #expect(scriptedFirst.unscriptedRequests.isEmpty)

        clock.advance(minutes: 60)
        let second = ScriptedTransport()
        scriptApp(second, app)
        AnalyticsFixtures.scriptLoaded(second, appID: app.id, files: firstFiles + [
            ("2026-11-30", [line("2026-11-29", "5")])
        ])
        let sync = await launch(second)
        #expect(Support.count(second, path: AnalyticsFixtures.segmentsPath("ins-\(app.id)-2026-11-29")) == 0)
        #expect(Support.count(second, path: AnalyticsFixtures.segmentsPath("ins-\(app.id)-2026-11-30")) == 1)
        let analytics = try #require(await sync.store.analytics(of: AppID(rawValue: app.id)))
        #expect(analytics.entries.reduce(0) { $0 + $1.counts } == 15)
    }

    /// The app with one live version and two reviews; the analytics part is left to the test.
    private func scriptApp(_ transport: ScriptedTransport, _ app: ASCFixtures.App) {
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([app]))
        transport.enqueue(path: Support.versions(app), body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: Support.reviews(app), body: ASCFixtures.reviewsPage(0 ..< 2))
    }

    @Test func daysOlderThanTheKeptRangeArePruned() async throws {
        let connector = try ASCConnector(secret: Support.secret(), transport: ScriptedTransport(), now: now)
        let today = UTCDays.start(of: clock.now)
        let old = today.addingTimeInterval(-Double(ConnectorCache.keptDayCount + 1) * 86400)
        let kept = today.addingTimeInterval(-Double(ConnectorCache.keptDayCount - 1) * 86400)
        let row = ASCAnalyticsRow(day: kept, appleID: "6400000201", event: "Page view", sourceType: "Web", counts: 1)
        await connector.seed(ConnectorCache(
            salesDays: [old: [], kept: []],
            analyticsFiles: ["6400000201": [old: [row], kept: [row]], "6400000202": [old: [row]]],
            analyticsRequested: ["6400000201": kept]
        ))
        let cache = try #require(await connector.cache())
        #expect(cache.salesDays.keys.sorted() == [kept])
        #expect(cache.analyticsFiles == ["6400000201": [kept: [row]]])
        #expect(cache.analyticsRequested == ["6400000201": kept])
    }

    @Test func anEditKeepsTheSalesDaysOnlyForTheSameVendorNumber() async throws {
        func connector(_ vendor: String) throws -> ASCConnector {
            var fields = Support.fields()
            fields["vendorNumber"] = vendor
            return try ASCConnector(secret: ASCConnector.secret(from: fields), transport: ScriptedTransport(), now: now)
        }
        let day = UTCDays.start(of: clock.now).addingTimeInterval(-86400)
        let row = ASCAnalyticsRow(day: day, appleID: "6400000201", event: "Page view", sourceType: "Web", counts: 1)
        let original = try connector("80000001")
        await original.seed(ConnectorCache(salesDays: [day: []], analyticsFiles: ["6400000201": [day: [row]]]))

        let same = try connector("80000001")
        await same.adopt(original)
        #expect(await same.cache()?.salesDays.keys.sorted() == [day])
        let other = try connector("80000002")
        await other.adopt(original)
        #expect(await other.cache()?.salesDays.isEmpty == true)
        #expect(await other.cache()?.analyticsFiles.isEmpty == false)
    }

    @Test func ratesAndRatingsAreNotFetchedAgainWithinTwelveHoursOfALaunch() async throws {
        try secrets.save(Support.secret(), account: Support.account)
        let apps = Support.apps(1)
        let first = ScriptedTransport()
        Support.scriptSync(first, apps)
        first.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        first.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([
            .init(id: 6_400_000_201, average: 4.5, count: 8)
        ]))
        _ = await launch(first, rates: true)
        #expect(first.unscriptedRequests.isEmpty)

        clock.advance(minutes: 60)
        let second = ScriptedTransport()
        Support.scriptSync(second, apps)
        let sync = await launch(second, rates: true)
        #expect(Support.count(second, path: RatesFixtures.path) == 0)
        #expect(Support.count(second, path: RatingsFixtures.path) == 0)
        #expect(second.unscriptedRequests.isEmpty)
        #expect(await sync.store.rates?.rates["USD"] == Decimal(string: "1.25"))
        #expect(await sync.store.ratings?.apps[AppID(rawValue: apps[0].id)]?.average == 4.5)

        clock.advance(minutes: 12 * 60)
        let third = ScriptedTransport()
        Support.scriptSync(third, apps)
        third.enqueue(path: RatesFixtures.path, body: RatesFixtures.file())
        third.enqueue(path: RatingsFixtures.path, body: RatingsFixtures.lookup([]))
        _ = await launch(third, rates: true)
        #expect(Support.count(third, path: RatesFixtures.path) == 1)
        #expect(Support.count(third, path: RatingsFixtures.path) == 1)
    }

    // MARK: - Google Play reviews

    private static func review(_ id: String, app: String = "com.example.app", day: Double) -> Review {
        Review(id: ReviewID(rawValue: "\(app)/\(id)"), app: AppID(rawValue: app), store: .googlePlay, version: nil,
               country: "", language: nil, stars: 4, author: "Sample Reviewer",
               date: Date(timeIntervalSince1970: 1_796_000_000 + day * 86400), title: nil, body: id,
               translation: nil, reply: nil, state: .needsReply)
    }

    @Test func mergedReviewsKeepEarlierOnesOfTheAppsStillThereNewestFirstUpToTheCap() {
        let apps = ["com.example.app", "com.example.other"].map {
            AppSummary(id: AppID(rawValue: $0), name: $0, tint: .lime, listings: [], isPinned: false)
        }
        var updated = Self.review("r2", day: 5)
        updated.reply = ReviewReply(text: "Thanks.", date: updated.date, viaMCP: false)
        let snapshot = SourceSnapshot(apps: apps, reviews: [Self.review("r4", day: 6), updated])
        let earlier = [
            Self.review("r1", day: 1), Self.review("r2", day: 5), Self.review("r3", day: 3),
            Self.review("o1", app: "com.example.other", day: 2), Self.review("g1", app: "com.example.gone", day: 9)
        ]
        let merged = LiveStore.mergedReviews(snapshot, earlier, perApp: 3)
        #expect(merged.map(\.body) == ["r4", "r2", "r3", "o1"])
        #expect(merged.first { $0.body == "r2" }?.reply?.text == "Thanks.")
    }

    @Test func googlePlayReviewsStayAcrossSyncsAndLaunches() async throws {
        try secrets.save(GooglePlayFixtures.secret(), account: SourceKind.googlePlay.rawValue)
        let package = "com.example.app"
        func review(_ id: String, seconds: Int, text: String = "Works well offline.") -> [String: Any] {
            var comment = GooglePlayFixtures.Comment()
            comment.seconds = String(seconds)
            comment.text = text
            return GooglePlayFixtures.review(id, comment)
        }
        let transport = ScriptedTransport()
        GooglePlayFixtures.scriptSync(transport, [package: [review("r1", seconds: 1_796_000_000),
                                                            review("r2", seconds: 1_796_000_100)]])
        let sync = await launch(transport)
        GooglePlayFixtures.scriptSync(transport, [package: [review("r2", seconds: 1_796_000_200, text: "Changed."),
                                                            review("r3", seconds: 1_796_000_300)]])
        try await sync.refresh()
        let reviews = try await sync.store.reviews(ReviewQuery(store: .all, view: .all))
        #expect(reviews.map(\.id.rawValue).sorted() == ["\(package)/r1", "\(package)/r2", "\(package)/r3"])
        #expect(reviews.first { $0.id.rawValue == "\(package)/r2" }?.body == "Changed.")

        let next = ScriptedTransport()
        GooglePlayFixtures.scriptSync(next, [package: [review("r4", seconds: 1_796_000_400)]])
        let relaunched = await launch(next)
        let kept = try await relaunched.store.reviews(ReviewQuery(store: .all, view: .all))
        #expect(kept.count == 4)
        #expect(snapshots.load(.googlePlay)?.snapshot.reviews.count == 4)
    }
}
