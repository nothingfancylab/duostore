import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Query = MetricQuery

/// Google Play in net revenue: its earnings in the value for the days the monthly earnings reports cover, its
/// estimated sales beside the value for the days after, and a joined app's money under the App Store app.
/// Rates: 1 EUR = 1.25 USD.
struct LiveStorePlayRevenueTests {
    private static let appStoreApp = AppID(rawValue: "6400000001")
    private static let joinedPackage = AppID(rawValue: "com.example.app")
    private static let soloPackage = AppID(rawValue: "com.example.solo")

    private static func day(_ month: Int, _ day: Int) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    /// 10:00 UTC on a day of 2026.
    private static func at(_ month: Int, _ dayOfMonth: Int) -> Date {
        day(month, dayOfMonth).addingTimeInterval(36000)
    }

    private static func entry(_ app: AppID, _ day: Date, _ amount: Decimal, _ currency: String) -> SalesEntry {
        SalesEntry(day: day, app: app, country: "DE", kind: .purchase, units: 1, proceeds: amount,
                   currency: currency)
    }

    private static let earnings = [
        entry(joinedPackage, day(11, 30), 4, "EUR"),
        entry(soloPackage, day(11, 20), 8, "USD")
    ]
    private static let estimate = [entry(joinedPackage, day(12, 18), 2, "EUR")]

    private func store(
        appStoreSales: [SalesEntry] = [entry(appStoreApp, day(11, 30), 10, "USD")],
        play: GooglePlaySales? = GooglePlaySales(
            state: .loaded, earnings: earnings, earningsThrough: day(11, 30), estimate: estimate
        ),
        appStore: Bool = true
    ) async throws -> LiveStore {
        let store = LiveStore(displayCurrency: "USD")
        if appStore {
            await store.replace(.appStoreConnect, with: SourceSnapshot(
                apps: [AppSummary(id: Self.appStoreApp, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
                sales: appStoreSales, salesState: .loaded, bundleIDs: [Self.appStoreApp: "com.example.app"]
            ))
        }
        await store.replace(.googlePlay, with: SourceSnapshot(
            apps: [Self.joinedPackage, Self.soloPackage].map {
                AppSummary(id: $0, name: $0.rawValue, tint: .cyan, listings: [], isPinned: true,
                           unlistedStores: [.googlePlay])
            },
            googlePlaySales: play
        ))
        try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        return store
    }

    private func revenue(_ store: LiveStore, _ query: MetricQuery) async throws -> KPI {
        try await #require(store.overview(query).kpis.first { $0.title == "Net revenue" })
    }

    private func query(_ now: Date, _ range: DateRangePreset = .last7Days, _ filter: StoreFilter = .all) -> Query {
        MetricQuery(store: filter, range: range, now: now)
    }

    @Test func aRangeTheEarningsCoverAddsGooglePlayToTheValueAndKeepsTheDelta() async throws {
        // Nov 24–30 against Nov 17–23.
        let kpi = try await revenue(store(), query(Self.at(12, 1)))
        // 10 USD from the App Store and 4 EUR (5 USD) from the joined app; 8 USD from the solo app the week before.
        #expect(kpi.value == .value("$15"))
        #expect(kpi.delta == Delta(current: 15, previous: 8))
        #expect(kpi.sub == "Proceeds after store fees")
        #expect(kpi.provenance.rows.contains { $0.label == "Source" && $0.text.contains("Google Play earnings") })
    }

    @Test func daysAfterTheEarningsShowTheEstimateBesideTheValueWithoutADelta() async throws {
        // Nov 20 – Dec 19: the earnings cover Nov 20–30 only.
        let kpi = try await revenue(store(), query(Self.at(12, 20), .last30Days))
        // 10 + 5 + 8 USD exact; 2 EUR (2.50 USD) estimated, never in the value.
        #expect(kpi.value == .value("$23"))
        #expect(kpi.delta == nil)
        // The App Store's part covers every day, Google Play's does not.
        #expect(kpi.sub == "Proceeds after store fees, Google Play through Nov 30, 2026")
        #expect(kpi.extras.map(\.line) == ["+ Google Play ≈ $2.50 before fees"])
        #expect(kpi.note == "\(kpi.sub) · + $2.50 Google Play sales (estimated)")
        let row = try #require(kpi.provenance.rows.first { $0.label == "Google Play estimate" })
        #expect(row.text.contains("$2.50"))
        #expect(row.text.contains("after Nov 30, 2026"))
    }

    @Test func anEstimateAloneLeavesTheDeltaAsTheExactNumbersGiveIt() async throws {
        // Dec 13–19 against Dec 6–12: App Store sales in both, no earnings report yet, one estimated sale.
        let store = try await store(
            appStoreSales: [
                Self.entry(Self.appStoreApp, Self.day(12, 15), 10, "USD"),
                Self.entry(Self.appStoreApp, Self.day(12, 8), 5, "USD")
            ],
            play: GooglePlaySales(state: .loaded, estimate: Self.estimate)
        )
        let kpi = try await revenue(store, query(Self.at(12, 20)))
        #expect(kpi.value == .value("$10"))
        #expect(kpi.delta == Delta(current: 10, previous: 5))
        #expect(kpi.sub == "Proceeds after store fees")
        #expect(kpi.extras.map(\.line) == ["+ Google Play ≈ $2.50 before fees"])
        #expect(kpi.note == "Proceeds after store fees · + $2.50 Google Play sales (estimated)")
    }

    @Test func googlePlayAloneWaitsForTheEarningsReportWithTheEstimateBeside() async throws {
        let kpi = try await revenue(store(), query(Self.at(12, 20), .last7Days, .only(.googlePlay)))
        #expect(kpi.value == .waiting(LiveStore.waitingForEarnings))
        #expect(kpi.delta == nil)
        #expect(kpi.sub == LiveStore.waitingForEarnings)
        #expect(kpi.note == "\(LiveStore.waitingForEarnings) · + $2.50 Google Play sales (estimated)")
    }

    @Test func googlePlayAloneShowsItsEarningsWithoutTheAppStore() async throws {
        let kpi = try await revenue(store(appStore: false), query(Self.at(12, 1), .last30Days, .only(.googlePlay)))
        #expect(kpi.value == .value("$13"))
    }

    @Test func reportsThatCannotBeReadLeaveTheAppStoreValueAndSaySo() async throws {
        let store = try await store(play: GooglePlaySales(state: .notAllowed))
        let all = try await revenue(store, query(Self.at(12, 1)))
        #expect(all.value == .value("$10"))
        #expect(all.provenance.rows.contains(ProvenanceRow(label: "Google Play", text: LiveStore.playNotAllowed)))
        let play = try await revenue(store, query(Self.at(12, 1), .last7Days, .only(.googlePlay)))
        #expect(play.value == .notAvailable(from: .googlePlay))
        #expect(play.sub == LiveStore.playNotAllowed)
    }

    @Test func withoutAReportsAddressNothingChanges() async throws {
        let kpi = try await revenue(store(play: nil), query(Self.at(12, 1)))
        #expect(kpi.value == .value("$10"))
        #expect(kpi.sub == "Proceeds after Apple’s commission")
        #expect(kpi.delta == Delta(current: 10, previous: 0))
    }

    @Test func thePulseAddsAJoinedAppsEarningsAndShowsASoloApp() async throws {
        let pulse = try await store().overview(query(Self.at(12, 1), .last30Days)).pulse
        let byApp = Dictionary(uniqueKeysWithValues: pulse.map { ($0.app.id, $0.netRevenue) })
        #expect(byApp[Self.appStoreApp] == .value(Money(amount: 15, currencyCode: "USD")))
        #expect(byApp[Self.soloPackage] == .value(Money(amount: 8, currencyCode: "USD")))
        let later = try await store().overview(query(Self.at(12, 20), .last7Days)).pulse
        #expect(later.first { $0.app.id == Self.soloPackage }?.netRevenue == .waiting(LiveStore.waitingForEarnings))
    }

    @Test func reportsThatCannotBeReadNeedAttentionUnderGooglePlay() async throws {
        let store = try await store(play: GooglePlaySales(state: .notAllowed))
        let items = try await store.overview(query(Self.at(12, 1))).attention
        #expect(items.contains { $0.id == "play-reports-not-allowed" && $0.target == .sources })
        let appStoreOnly = try await store.overview(query(Self.at(12, 1), .last7Days, .only(.appStore))).attention
        #expect(!appStoreOnly.contains { $0.id == "play-reports-not-allowed" })
        let unreadable = try await self.store(play: GooglePlaySales(state: .unreadable))
        #expect(try await unreadable.overview(query(Self.at(12, 1))).attention.contains {
            $0.id == "play-reports-unreadable"
        })
    }

    @Test func theOverviewCarriesGooglePlaysEarningsAndEstimateForMCP() async throws {
        let overview = try await store().overview(query(Self.at(12, 20), .last30Days))
        let sales = try #require(overview.googlePlaySales)
        #expect(sales.state == .loaded)
        #expect(sales.earningsThrough == Self.day(11, 30))
        // Nov 20–30: 4 EUR (5 USD) and 8 USD exact; Dec 18: 2 EUR (2.50 USD) estimated.
        #expect(sales.earnings == .value(Money(amount: 13, currencyCode: "USD")))
        #expect(sales.estimate == .value(Money(amount: 2.5, currencyCode: "USD")))
        let appStoreOnly = query(Self.at(12, 20), .last30Days, .only(.appStore))
        #expect(try await store().overview(appStoreOnly).googlePlaySales == nil)
        #expect(try await store(play: nil).overview(query(Self.at(12, 20))).googlePlaySales == nil)
        let refused = try await store(play: GooglePlaySales(state: .notAllowed)).overview(query(Self.at(12, 20)))
        #expect(refused.googlePlaySales?.state == .notAllowed)
        #expect(refused.googlePlaySales?.earnings == .notAvailable(from: .googlePlay))
    }
}
