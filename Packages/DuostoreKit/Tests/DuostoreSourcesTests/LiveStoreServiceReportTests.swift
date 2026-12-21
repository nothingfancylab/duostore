import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The RevenueCat, AdMob and Firebase Analytics source reports, each built from its own snapshot. Display
/// currency USD; rates: 1 EUR = 1.25 USD = 0.8 GBP.
struct LiveStoreServiceReportTests {
    static let kiln = AppID(rawValue: "6400000201")
    static let ember = AppID(rawValue: "com.example.ember")
    static let kilnAd = "ca-app-pub-0000000000000000~0000000001"
    static let emberAd = "ca-app-pub-0000000000000000~0000000002"
    private static let pebbleAd = "ca-app-pub-0000000000000000~0000000003"

    static func day(_ month: Int, _ day: Int) -> Date {
        LiveStoreStoreReportTests.day(month, day)
    }

    /// Kiln on the App Store (bundle ID com.example.kiln.ios) and Ember on Google Play.
    func store(rates: Bool = true) async throws -> LiveStore {
        let store = LiveStore(displayCurrency: "USD")
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.kiln, name: "Kiln", tint: .lime, listings: [], isPinned: true)],
            bundleIDs: [Self.kiln: "com.example.kiln.ios"]
        ))
        await store.replace(.googlePlay, with: SourceSnapshot(apps: [
            AppSummary(id: Self.ember, name: "Ember", tint: .cyan, listings: [], isPinned: true,
                       unlistedStores: [.googlePlay])
        ]))
        if rates {
            try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        }
        return store
    }

    func query(
        _ source: SourceKind, _ now: Date, _ range: DateRangePreset? = .last7Days, app: AppID? = nil,
        store: Store? = nil
    ) -> SourceReportQuery {
        SourceReportQuery(source: source, range: range, app: app, store: store, now: now)
    }

    func figure(_ figures: [ReportFigure], _ id: String) throws -> ReportFigure {
        try #require(figures.first { $0.id == id })
    }

    func series(_ report: SourceReport, _ id: String) throws -> [Double] {
        try #require(report.daily.first { $0.figureID == id }).days.map(\.value)
    }

    func expectOffer(_ report: SourceReport) {
        let offer = SourceOffer.of(report.source)
        #expect(report.figures.map(\.id) == offer.figures)
        #expect(report.daily.map(\.figureID) == offer.daily)
        #expect(report.scope == offer.scope)
    }

    // MARK: - RevenueCat

    private func revenueCatStore() async throws -> LiveStore {
        let store = try await store()
        let earlier = Self.day(12, 1).addingTimeInterval(3600)
        let later = Self.day(12, 1).addingTimeInterval(7200)
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "EUR",
            metrics: [
                RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 120, period: "P0D",
                                 updatedAt: earlier),
                RevenueCatMetric(id: "active_trials", name: "Active Trials", value: 8, period: "P0D",
                                 updatedAt: later),
                RevenueCatMetric(id: "mrr", name: "MRR", value: 400, period: "P0D", updatedAt: earlier),
                RevenueCatMetric(id: "revenue", name: "Revenue", value: 1000, period: "P28D", updatedAt: earlier)
            ]
        )))
        return store
    }

    @Test func revenueCatReportEqualsSubscriptionOverview() async throws {
        let store = try await revenueCatStore()
        let overview = try #require(await store.subscriptionOverview())
        let report = try await store.sourceReport(query(.revenueCat, Self.day(12, 2), nil))

        expectOffer(report)
        #expect(report.figures.map(\.id) == overview.figures.map(\.id))
        #expect(report.figures.map(\.title) == overview.figures.map(\.title))
        #expect(report.figures.map(\.value) == overview.figures.map(\.value))
        #expect(report.figures.map(\.currency) == overview.figures.map(\.currency))
        // 400 EUR and 1,000 EUR at 1.25.
        #expect(report.figures.map(\.value) == [.value(120), .value(8), .value(500), .value(1250)])
        #expect(report.figures.map(\.unit) == [.count, .count, .money, .money])
        #expect(try figure(report.figures, "mrr").original == Money(amount: 400, currencyCode: "EUR"))
        #expect(try figure(report.figures, "active_trials").original == nil)
        #expect(report.figures.allSatisfy { !$0.estimated })
        #expect(report.rows.isEmpty)
        #expect(report.daily.isEmpty)
        #expect(report.notes == [LiveStore.wholeProject, "Revenue is gross revenue over the last 28 days."])
        #expect(report.asOf == overview.updatedAt)
        #expect(report.asOf == Self.day(12, 1).addingTimeInterval(7200))
    }

    @Test func revenueCatReportWithoutARevenuePeriodHasNoPeriodNote() async throws {
        let store = try await store()
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "USD",
            metrics: [RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 120,
                                       period: "P0D", updatedAt: nil)]
        )))
        let report = try await store.sourceReport(query(.revenueCat, Self.day(12, 2), nil))
        #expect(report.notes == [LiveStore.wholeProject])
    }

    @Test func revenueInAnUnlistedCurrencySaysWhyItHasNoValue() async throws {
        let store = try await store()
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Sample project", currency: "XTS",
            metrics: [RevenueCatMetric(id: "mrr", name: "MRR", value: 40, period: "P0D", updatedAt: nil)]
        )))
        let report = try await store.sourceReport(query(.revenueCat, Self.day(12, 2), nil))
        #expect(try figure(report.figures, "mrr").value == .notAvailable(from: .revenueCat))
        #expect(try report.notes == [LiveStore.wholeProject, #require(LiveStore.unlistedNote(["XTS"]))])
    }

    @Test func adEarningsInAnUnlistedCurrencySayWhyTheyHaveNoValue() async throws {
        let store = try await store()
        await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
            currency: "XTS", timeZone: "America/Los_Angeles",
            apps: [AdMobApp(appID: Self.kilnAd, name: "Kiln", platform: "IOS", storeID: Self.kiln.rawValue)],
            days: [AdMobDayRow(day: Self.day(11, 30), appID: Self.kilnAd, earningsMicros: 1_000_000, impressions: 5)]
        )))
        let report = try await store.sourceReport(query(.adMob, Self.day(12, 2)))
        #expect(try figure(report.figures, "earnings").value == .notAvailable(from: .adMob))
        #expect(try figure(report.figures, "impressions").value == .value(5))
        #expect(try report.notes == [#require(LiveStore.unlistedNote(["XTS"]))])
    }

    /// A quiet week is not old data: the days read count, not only the days with a row.
    @Test func asOfIsTheNewestDayThatIsFinalWhenNoLaterDayHasARow() async throws {
        let store = try await store()
        let row = AdMobDayRow(day: Self.day(11, 3), appID: Self.kilnAd, earningsMicros: 1, impressions: 1)
        for (rows, expected) in [([], Self.day(11, 28)), ([row], Self.day(11, 28))] {
            await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
                currency: "USD", timeZone: "America/Los_Angeles", apps: [], days: rows
            ), settledThrough: Self.day(11, 28)))
            await store.replace(.firebaseAnalytics, with: SourceSnapshot(
                firebase: FirebaseAnalyticsData(streams: [], days: [], versions: []), settledThrough: Self.day(11, 28)
            ))
            await store.replace(.appStoreConnect, with: SourceSnapshot(
                salesState: .loaded, settledThrough: Self.day(11, 28)
            ))
            for source in [SourceKind.adMob, .firebaseAnalytics, .appStoreConnect] {
                #expect(try await store.sourceReport(query(source, Self.day(12, 2))).asOf == expected, "\(source)")
            }
        }
    }

    @Test func revenueCatReportRefusesAStoreFilter() async throws {
        let store = try await revenueCatStore()
        await #expect(throws: SourceReportError.unsupportedFilter(source: .revenueCat, filter: .store, supported: [])) {
            try await store.sourceReport(query(.revenueCat, Self.day(12, 2), nil, store: .appStore))
        }
    }

    // MARK: - AdMob

    /// Nov 25 – Dec 1 is the last 7 days on Dec 2. Earnings in EUR.
    private func adMobStore(rates: Bool = true) async throws -> LiveStore {
        let store = try await store(rates: rates)
        let row = { (day: Date, app: String, micros: Int64, impressions: Double) in
            AdMobDayRow(day: day, appID: app, earningsMicros: micros, impressions: impressions)
        }
        await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
            currency: "EUR", timeZone: "America/Los_Angeles",
            apps: [
                AdMobApp(appID: Self.kilnAd, name: "Kiln", platform: "IOS", storeID: Self.kiln.rawValue),
                AdMobApp(appID: Self.emberAd, name: "Ember", platform: "ANDROID", storeID: Self.ember.rawValue),
                // A manual app: no store id, so no connected app.
                AdMobApp(appID: Self.pebbleAd, name: "Pebble", platform: "ANDROID", storeID: nil)
            ],
            days: [
                row(Self.day(11, 30), Self.kilnAd, 2_000_000, 100),
                row(Self.day(11, 26), Self.kilnAd, 1_000_000, 50),
                row(Self.day(11, 29), Self.emberAd, 4_000_000, 200),
                row(Self.day(11, 28), Self.pebbleAd, 2_000_000, 80),
                // The week before.
                row(Self.day(11, 20), Self.kilnAd, 10_000_000, 999),
                // An app not in the account's list never counts.
                row(Self.day(11, 30), "ca-app-pub-0000000000000000~0000000009", 5_000_000, 500)
            ]
        )))
        return store
    }

    private func value(_ money: Availability<Money>) -> Availability<Double> {
        money.map { LiveStore.double($0.amount) }
    }

    @Test func adMobTotalsEqualAdsOverview() async throws {
        let store = try await adMobStore()
        let now = Self.day(12, 2)
        for (storeFilter, filter) in [(nil, StoreFilter.all), (Store.googlePlay, .only(.googlePlay))] {
            let overview = try #require(await store.adsOverview(MetricQuery(store: filter, range: .last7Days,
                                                                            now: now)))
            let report = try await store.sourceReport(query(.adMob, now, store: storeFilter))
            #expect(try figure(report.figures, "earnings").value == value(overview.total.earnings))
            #expect(try figure(report.figures, "impressions").value == .value(overview.total.impressions))
            #expect(report.rows.map(\.sourceID) == overview.apps.map(\.adAppID))
        }

        let report = try await store.sourceReport(query(.adMob, now))
        expectOffer(report)
        // 9 EUR at 1.25.
        let earnings = try figure(report.figures, "earnings")
        #expect(earnings.value == .value(11.25))
        #expect(earnings.unit == .money)
        #expect(earnings.currency == "USD")
        #expect(earnings.original == Money(amount: 9, currencyCode: "EUR"))
        #expect(try figure(report.figures, "impressions").value == .value(430))
        #expect(report.figures.allSatisfy { $0.estimated })
        #expect(report.rows.flatMap(\.figures).allSatisfy { $0.estimated })
        // Nov 25 … Dec 1.
        #expect(try series(report, "earnings") == [0, 1.25, 0, 2.5, 5, 2.5, 0])
        #expect(try series(report, "impressions") == [0, 50, 0, 80, 200, 100, 0])
        #expect(report.asOf == Self.day(11, 30))
        #expect(report.scope == .perApp)
    }

    @Test func adMobUnmatchedAppIsARowWithoutAppAndCountsInTotals() async throws {
        let store = try await adMobStore()
        let report = try await store.sourceReport(query(.adMob, Self.day(12, 2)))
        #expect(report.rows.map(\.app) == [Self.kiln, Self.ember, nil])
        #expect(report.rows.map(\.store) == [.appStore, .googlePlay, .googlePlay])
        #expect(report.rows.map(\.name) == ["Kiln", "Ember", "Pebble"])
        let pebble = try #require(report.rows.last)
        #expect(try figure(pebble.figures, "earnings").value == .value(2.5))
        #expect(try figure(pebble.figures, "earnings").original == Money(amount: 2, currencyCode: "EUR"))
        #expect(try figure(pebble.figures, "impressions").value == .value(80))
        #expect(try figure(report.figures, "earnings").value == .value(11.25))

        // An app filter keeps only the rows matched to it.
        let ember = try await store.sourceReport(query(.adMob, Self.day(12, 2), app: Self.ember))
        #expect(ember.rows.map(\.sourceID) == [Self.emberAd])
        #expect(try figure(ember.figures, "earnings").value == .value(5))
        #expect(try figure(ember.figures, "impressions").value == .value(200))
    }

    @Test func adMobStoreFilterKeepsOnePlatform() async throws {
        let store = try await adMobStore()
        let apple = try await store.sourceReport(query(.adMob, Self.day(12, 2), store: .appStore))
        #expect(apple.rows.map(\.sourceID) == [Self.kilnAd])
        #expect(try figure(apple.figures, "earnings").value == .value(3.75))
        #expect(try figure(apple.figures, "impressions").value == .value(150))

        let play = try await store.sourceReport(query(.adMob, Self.day(12, 2), store: .googlePlay))
        #expect(play.rows.map(\.sourceID) == [Self.emberAd, Self.pebbleAd])
        #expect(try figure(play.figures, "earnings").value == .value(7.5))
    }

    @Test func adMobStoreFilterThatKeepsNoRowIsNotAvailableNotZero() async throws {
        let store = try await adMobStore()
        await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
            currency: "EUR", timeZone: "America/Los_Angeles",
            apps: [AdMobApp(appID: Self.emberAd, name: "Ember", platform: "ANDROID", storeID: Self.ember.rawValue)],
            days: [AdMobDayRow(day: Self.day(11, 29), appID: Self.emberAd, earningsMicros: 4_000_000,
                               impressions: 200)]
        )))
        let report = try await store.sourceReport(query(.adMob, Self.day(12, 2), store: .appStore))
        #expect(report.rows.isEmpty)
        #expect(report.figures.map(\.value) == [.notAvailable(from: .adMob), .notAvailable(from: .adMob)])
    }

    @Test func adMobMissingRatesWaitWithOriginal() async throws {
        let store = try await adMobStore(rates: false)
        let report = try await store.sourceReport(query(.adMob, Self.day(12, 2)))
        let earnings = try figure(report.figures, "earnings")
        #expect(earnings.value == .waiting(LiveStore.waitingForRates))
        #expect(earnings.original == Money(amount: 9, currencyCode: "EUR"))
        #expect(try series(report, "earnings").isEmpty)
        #expect(try figure(report.figures, "impressions").value == .value(430))
        #expect(try figure(report.rows[0].figures, "earnings").original == Money(amount: 3, currencyCode: "EUR"))
    }

    @Test func adMobAppWithoutAdAppsIsNotAvailableNotZero() async throws {
        let store = try await adMobStore()
        await store.replace(.googlePlay, with: SourceSnapshot(apps: [
            AppSummary(id: Self.ember, name: "Ember", tint: .cyan, listings: [], isPinned: true,
                       unlistedStores: [.googlePlay]),
            AppSummary(id: AppID(rawValue: "com.example.loom"), name: "Loom", tint: .lime, listings: [],
                       isPinned: true, unlistedStores: [.googlePlay])
        ]))
        let report = try await store.sourceReport(query(.adMob, Self.day(12, 2),
                                                        app: AppID(rawValue: "com.example.loom")))
        #expect(report.rows.isEmpty)
        #expect(report.figures.map(\.value) == [.notAvailable(from: .adMob), .notAvailable(from: .adMob)])
    }
}
