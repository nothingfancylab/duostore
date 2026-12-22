import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The App Store Connect and Google Play source reports, built from each source's own snapshot, and the coverage
/// of the overview's tiles. Rates: 1 EUR = 1.25 USD = 0.8 GBP; RUB is not listed.
struct LiveStoreStoreReportTests {
    static let kiln = AppID(rawValue: "6400000101")
    private static let loom = AppID(rawValue: "6400000102")
    static let kilnPackage = AppID(rawValue: "com.example.kiln")
    static let emberPackage = AppID(rawValue: "com.example.ember")

    static func day(_ month: Int, _ day: Int) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    /// 10:00 UTC on a day of 2026.
    static func at(_ month: Int, _ dayOfMonth: Int) -> Date {
        day(month, dayOfMonth).addingTimeInterval(36000)
    }

    private static func entry(
        _ app: AppID, _ day: Date, _ amount: Decimal, _ currency: String,
        kind: SalesKind = .purchase, units: Decimal = 1
    ) -> SalesEntry {
        SalesEntry(day: day, app: app, country: "DE", kind: kind, units: units, proceeds: amount, currency: currency)
    }

    // MARK: - App Store Connect

    /// Nov 25 – Dec 1 is the last 7 days on Dec 2.
    private static let appStoreSales = [
        entry(kiln, day(11, 30), 10, "USD", kind: .download, units: 2),
        entry(kiln, day(11, 30), 4, "EUR"),
        entry(kiln, day(11, 26), 8, "GBP"),
        // A refund.
        entry(kiln, day(11, 26), -5, "USD", units: -1),
        // Left out: the rates do not list RUB.
        entry(kiln, day(11, 29), 300, "RUB"),
        entry(loom, day(11, 29), 6, "USD"),
        entry(loom, day(11, 28), 0, "USD", kind: .download, units: 3),
        // An app not in the account.
        entry(AppID(rawValue: "6499999999"), day(11, 30), 1000, "USD"),
        // The week before.
        entry(kiln, day(11, 20), 20, "USD")
    ]

    private static let ratings = StoreRatings(storefronts: ["us"], apps: [
        kiln: AppRating(average: 4.5, count: 10, storefronts: ["us"]),
        loom: AppRating(average: 4.0, count: 30, storefronts: ["us"])
    ])

    func appStoreStore(rates: Bool = true, play: Bool = false) async throws -> LiveStore {
        let store = LiveStore(displayCurrency: "USD")
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [
                AppSummary(id: Self.kiln, name: "Kiln", tint: .lime, listings: [], isPinned: true),
                AppSummary(id: Self.loom, name: "Loom", tint: .cyan, listings: [], isPinned: true)
            ],
            sales: Self.appStoreSales, salesState: .loaded
        ))
        if play {
            await store.replace(.googlePlay, with: SourceSnapshot(apps: [
                AppSummary(id: Self.emberPackage, name: "Ember", tint: .cyan, listings: [], isPinned: true,
                           unlistedStores: [.googlePlay])
            ]))
        }
        if rates {
            try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        }
        await store.setRatings(Self.ratings)
        return store
    }

    func query(
        _ source: SourceKind, _ now: Date, _ range: DateRangePreset? = .last7Days, app: AppID? = nil,
        store: Store? = nil
    ) -> SourceReportQuery {
        SourceReportQuery(source: source, range: range, app: app, store: store, now: now)
    }

    func figure(_ report: SourceReport, _ id: String) throws -> ReportFigure {
        try #require(report.figures.first { $0.id == id })
    }

    func series(_ report: SourceReport, _ id: String) throws -> [DayValue] {
        try #require(report.daily.first { $0.figureID == id }).days
    }

    @Test func appStoreReportMatchesTheOverviewTiles() async throws {
        let store = try await appStoreStore()
        let now = Self.at(12, 2)
        let overview = try await store.overview(MetricQuery(store: .only(.appStore), range: .last7Days, now: now))
        let report = try await store.sourceReport(query(.appStoreConnect, now))
        let revenueTile = try #require(overview.kpis.first { $0.title == "Net revenue" })
        let downloadsTile = try #require(overview.kpis.first { $0.title == "Downloads" })

        let revenue = try figure(report, "netRevenue")
        // 10 USD + 4 EUR (5 USD) + 8 GBP (12.50 USD) − 5 USD + 6 USD; RUB and the unknown app left out.
        #expect(revenue.value == .value(28.5))
        #expect(revenue.unit == .money)
        #expect(revenue.currency == "USD")
        #expect(revenue.original == nil)
        #expect(revenueTile.value == .value(Format.money(Money(amount: 28.5, currencyCode: "USD"))))
        #expect(try series(report, "netRevenue") == revenueTile.spark)

        let downloads = try figure(report, "downloads")
        #expect(downloads.value == .value(5))
        #expect(downloadsTile.value == .value(Format.count(5)))
        #expect(try series(report, "downloads") == downloadsTile.spark)

        // Weighted by count: (4.5 × 10 + 4.0 × 30) / 40.
        #expect(try figure(report, "rating").value == .value(4.125))
        #expect(report.figures.map(\.id) == SourceOffer.of(.appStoreConnect).figures)
        #expect(report.daily.map(\.figureID) == ["netRevenue", "downloads"])
        #expect(report.scope == .perApp)
        #expect(report.asOf == Self.day(11, 30))
        #expect(report.notes == ["Without 1 currency the rates do not list: RUB"])

        #expect(report.rows.map(\.sourceID) == [Self.kiln.rawValue, Self.loom.rawValue])
        #expect(report.rows.map(\.app) == [Self.kiln, Self.loom])
        #expect(report.rows.map(\.store) == [.appStore, .appStore])
        #expect(report.rows.map(\.name) == ["Kiln", "Loom"])
        let kiln = report.rows[0].figures
        #expect(kiln.map(\.id) == ["netRevenue", "downloads", "rating"])
        #expect(kiln.map(\.value) == [.value(22.5), .value(2), .value(4.5)])
    }

    @Test func appStoreAppFilterKeepsOneApp() async throws {
        let store = try await appStoreStore()
        let report = try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2), app: Self.loom))
        #expect(try figure(report, "netRevenue").value == .value(6))
        #expect(try figure(report, "downloads").value == .value(3))
        #expect(try figure(report, "rating").value == .value(4.0))
        #expect(report.rows.map(\.sourceID) == [Self.loom.rawValue])
    }

    @Test func appStoreWithoutAnyRatingIsNotAvailableAndSaysSo() async throws {
        let store = try await appStoreStore()
        await store.setRatings(StoreRatings(storefronts: ["us"], apps: [:]))
        let report = try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2)))
        #expect(try figure(report, "rating").value == .notAvailable(from: .appStoreConnect))
        #expect(report.notes.contains("No ratings yet."))
        #expect(report.rows.allSatisfy { $0.figures.last?.value == .notAvailable(from: .appStoreConnect) })
    }

    @Test func appStoreWithoutRatesWaitsForRevenueOnly() async throws {
        let store = try await appStoreStore(rates: false)
        let report = try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2)))
        #expect(try figure(report, "netRevenue").value == .waiting(LiveStore.waitingForRates))
        #expect(try series(report, "netRevenue").isEmpty)
        #expect(try figure(report, "downloads").value == .value(5))
    }

    @Test func appWithoutRowsIsNotAvailableNotZero() async throws {
        let store = try await appStoreStore(play: true)
        let report = try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2), app: Self.emberPackage))
        #expect(report.figures.map(\.value) == Array(
            repeating: .notAvailable(from: .appStoreConnect), count: report.figures.count
        ))
        #expect(report.figures.count == 3)
        #expect(report.rows.isEmpty)
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
    }

    @Test func unknownAppThrows() async throws {
        let store = try await appStoreStore()
        let nowhere = AppID(rawValue: "com.example.nowhere")
        await #expect(throws: RepositoryError.unknownApp(nowhere)) {
            try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2), app: nowhere))
        }
    }

    @Test func noSnapshotThrowsNoData() async throws {
        let store = try await appStoreStore()
        await #expect(throws: SourceReportError.noData(.googlePlay)) {
            try await store.sourceReport(query(.googlePlay, Self.at(12, 2)))
        }
    }

    @Test func anUnsupportedFilterIsRefusedBeforeAnythingElse() async {
        let store = LiveStore()
        await #expect(throws: SourceReportError.unsupportedFilter(
            source: .appStoreConnect, filter: .store, supported: [.range, .app]
        )) {
            try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2), store: .appStore))
        }
    }

    @Test func theRepositoryServesTheLiveReport() async throws {
        let repository: any MetricsRepository = try await appStoreStore()
        let report = try await repository.sourceReport(query(.appStoreConnect, Self.at(12, 2)))
        #expect(report.source == .appStoreConnect)
    }
}

// MARK: - App Store Connect without sales

extension LiveStoreStoreReportTests {
    @Test func appStoreWithoutSalesIsNotAvailableAndSaysWhy() async throws {
        let store = LiveStore(displayCurrency: "USD")
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.kiln, name: "Kiln", tint: .lime, listings: [], isPinned: true)],
            salesState: .noVendorNumber
        ))
        try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        let report = try await store.sourceReport(query(.appStoreConnect, Self.at(12, 2)))
        #expect(try figure(report, "netRevenue").value == .notAvailable(from: .appStoreConnect))
        #expect(try figure(report, "downloads").value == .notAvailable(from: .appStoreConnect))
        #expect(report.daily.allSatisfy { $0.days.isEmpty })
        #expect(report.notes == [LiveStore.noVendorNumber])
        #expect(report.asOf == nil)
    }
}

// MARK: - Google Play

extension LiveStoreStoreReportTests {
    /// Earnings through Nov 30; estimates after it. The last 7 days on Dec 6 are Nov 29 – Dec 5.
    private static let earnings = [
        entry(kilnPackage, day(11, 29), 4, "EUR"),
        entry(kilnPackage, day(11, 30), 4, "EUR"),
        entry(emberPackage, day(11, 30), 2, "EUR"),
        // Before the window.
        entry(kilnPackage, day(11, 20), 100, "EUR")
    ]
    private static let estimate = [
        entry(kilnPackage, day(12, 1), 2, "EUR"),
        entry(emberPackage, day(12, 5), 2, "EUR"),
        // Within the earnings reports: never an estimate.
        entry(kilnPackage, day(11, 30), 50, "EUR")
    ]

    func playStore(
        sales: GooglePlaySales? = GooglePlaySales(
            state: .loaded, earnings: earnings, earningsThrough: day(11, 30), estimate: estimate
        ),
        stats: PlayStats? = nil, vitals: PlayVitals? = nil, rates: Bool = true
    ) async throws -> LiveStore {
        let store = LiveStore(displayCurrency: "USD")
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.kiln, name: "Kiln", tint: .lime, listings: [], isPinned: true),
                   AppSummary(id: Self.loom, name: "Loom", tint: .cyan, listings: [], isPinned: true)],
            salesState: .loaded, bundleIDs: [Self.kiln: "com.example.kiln", Self.loom: "com.example.loom"]
        ))
        await store.replace(.googlePlay, with: SourceSnapshot(
            apps: [Self.kilnPackage, Self.emberPackage].map {
                AppSummary(id: $0, name: $0.rawValue, tint: .cyan, listings: [], isPinned: true,
                           unlistedStores: [.googlePlay])
            },
            googlePlaySales: sales, playStats: stats, playVitals: vitals
        ))
        if rates {
            try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        }
        return store
    }

    @Test func playReportSplitsEarningsAndEstimateAtEarningsThrough() async throws {
        let report = try await playStore().sourceReport(query(.googlePlay, Self.at(12, 6)))
        let earnings = try figure(report, "earnings")
        // 4 + 4 + 2 EUR on Nov 29–30.
        #expect(earnings.value == .value(12.5))
        #expect(earnings.original == Money(amount: 10, currencyCode: "EUR"))
        #expect(earnings.currency == "USD")
        #expect(!earnings.estimated)
        let estimated = try figure(report, "estimatedSales")
        // 2 + 2 EUR on Dec 1–5.
        #expect(estimated.value == .value(5))
        #expect(estimated.original == Money(amount: 4, currencyCode: "EUR"))
        #expect(estimated.estimated)

        #expect(try series(report, "earnings").map(\.value) == [5, 7.5, 0, 0, 0, 0, 0])
        #expect(try series(report, "estimatedSales").map(\.value) == [0, 0, 2.5, 0, 0, 0, 2.5])
        #expect(try series(report, "earnings").map(\.day) == [Self.day(11, 29), Self.day(11, 30)]
            + (1 ... 5).map { Self.day(12, $0) })
        #expect(report.asOf == Self.day(12, 5))
        #expect(report.notes == [LiveStore.playEarningsCover(Self.day(11, 30))])
        #expect(report.notes.first?.contains("Nov 30, 2026") == true)

        #expect(report.rows.map(\.sourceID) == [Self.kilnPackage.rawValue, Self.emberPackage.rawValue])
        // The joined package is shown as its App Store app.
        #expect(report.rows.map(\.app) == [Self.kiln, Self.emberPackage])
        #expect(report.rows.map(\.store) == [.googlePlay, .googlePlay])
        #expect(report.rows[0].name == "Kiln")
        #expect(report.rows[0].figures.prefix(2).map(\.value) == [.value(10), .value(2.5)])
        #expect(report.rows[1].figures.prefix(2).map(\.value) == [.value(2.5), .value(2.5)])
    }

    @Test func playAppFilterMatchesTheShownApp() async throws {
        let report = try await playStore().sourceReport(query(.googlePlay, Self.at(12, 6), app: Self.kiln))
        #expect(try figure(report, "earnings").value == .value(10))
        #expect(try figure(report, "estimatedSales").value == .value(2.5))
        #expect(report.rows.map(\.sourceID) == [Self.kilnPackage.rawValue])
    }

    @Test func anAppStoreOnlyAppIsNotAvailableOnGooglePlay() async throws {
        let report = try await playStore().sourceReport(query(.googlePlay, Self.at(12, 6), app: Self.loom))
        #expect(report.figures.map(\.id) == SourceOffer.of(.googlePlay).figures)
        #expect(report.figures.allSatisfy { $0.value == .notAvailable(from: .googlePlay) })
        #expect(report.rows.isEmpty)
    }

    @Test func playRangeWhollyAfterEarningsThroughWaits() async throws {
        // Dec 13–19, all after Nov 30.
        let report = try await playStore().sourceReport(query(.googlePlay, Self.at(12, 20)))
        let earnings = try figure(report, "earnings")
        #expect(earnings.value == .waiting(LiveStore.waitingForEarnings))
        #expect(earnings.original == nil)
        #expect(try series(report, "earnings").isEmpty)
        #expect(try figure(report, "estimatedSales").value == .value(0))
    }

    @Test func missingRatesKeepTheOriginalAmount() async throws {
        let report = try await playStore(rates: false).sourceReport(query(.googlePlay, Self.at(12, 6)))
        let earnings = try figure(report, "earnings")
        #expect(earnings.value == .waiting(LiveStore.waitingForRates))
        #expect(earnings.original == Money(amount: 10, currencyCode: "EUR"))
        #expect(earnings.currency == "USD")
    }

    @Test func mixedCurrenciesHaveNoOriginal() async throws {
        let sales = GooglePlaySales(state: .loaded, earnings: Self.earnings, earningsThrough: Self.day(11, 30),
                                    estimate: Self.estimate + [Self.entry(
                                        Self.emberPackage,
                                        Self.day(12, 2),
                                        3,
                                        "USD"
                                    )])
        let report = try await playStore(sales: sales).sourceReport(query(.googlePlay, Self.at(12, 6)))
        let estimated = try figure(report, "estimatedSales")
        #expect(estimated.value == .value(8))
        #expect(estimated.original == nil)
    }

    @Test func anUnlistedCurrencyAddsNothingToTheDailySeries() async throws {
        // 300 RUB alone on Dec 3; the rates do not list RUB.
        let sales = GooglePlaySales(state: .loaded, earnings: Self.earnings, earningsThrough: Self.day(11, 30),
                                    estimate: Self.estimate + [Self.entry(
                                        Self.emberPackage,
                                        Self.day(12, 3),
                                        300,
                                        "RUB"
                                    )])
        let report = try await playStore(sales: sales).sourceReport(query(.googlePlay, Self.at(12, 6)))
        let estimated = try figure(report, "estimatedSales")
        #expect(estimated.value == .value(5))
        #expect(estimated.original == nil)
        #expect(try series(report, "estimatedSales").map(\.value) == [0, 0, 2.5, 0, 0, 0, 2.5])
        #expect(report.notes.contains("Without 1 currency the rates do not list: RUB"))
    }

    @Test func aFigureOnlyInAnUnlistedCurrencySaysWhyItHasNoValue() async throws {
        let sales = GooglePlaySales(state: .loaded, earnings: Self.earnings, earningsThrough: Self.day(11, 30),
                                    estimate: [Self.entry(Self.emberPackage, Self.day(12, 3), 300, "RUB")])
        let report = try await playStore(sales: sales).sourceReport(query(.googlePlay, Self.at(12, 6)))
        let estimated = try figure(report, "estimatedSales")
        #expect(estimated.value == .notAvailable(from: .googlePlay))
        #expect(estimated.original == Money(amount: 300, currencyCode: "RUB"))
        #expect(report.notes.contains("Without 1 currency the rates do not list: RUB"))
    }

    @Test func unreadableReportsAreNotAvailableAndSaySo() async throws {
        let report = try await playStore(sales: GooglePlaySales(state: .notAllowed))
            .sourceReport(query(.googlePlay, Self.at(12, 6)))
        #expect(report.figures.prefix(2).allSatisfy { $0.value == .notAvailable(from: .googlePlay) })
        #expect(report.notes == [LiveStore.playNotAllowed])
        #expect(report.rows.map(\.figures.count) == [11, 11])
    }

    @Test func noReportsAddressIsNotAvailableAndSaysSo() async throws {
        // The rates need no reports address; here Google refuses them for both apps.
        let refused = PlayVitals(apps: [Self.kilnPackage, Self.emberPackage].map {
            PlayVitalsApp(app: $0, state: .notAllowed)
        })
        let report = try await playStore(sales: nil, vitals: refused)
            .sourceReport(query(.googlePlay, Self.at(12, 6)))
        #expect(report.figures.map(\.id) == SourceOffer.of(.googlePlay).figures)
        #expect(report.rows.count == 2)
        #expect((report.figures + report.rows.flatMap(\.figures)).allSatisfy {
            $0.value == .notAvailable(from: .googlePlay)
        })
        #expect(report.notes == [
            "Earnings, estimated sales, installs, ratings and crash counts need the reports address: add it in "
                + "Sources › Google Play › Edit…",
            LiveStore.playVitalsNotAllowed, LiveStore.playVitalsHaveNoTotal
        ])
        #expect(report.asOf == nil)
    }
}
