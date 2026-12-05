import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Net revenue from sales reports, converted to the display currency, on the overview, the pulse and
/// the product page's countries.
struct LiveStoreRevenueTests {
    private static let now = Date(timeIntervalSince1970: 1_796_205_600) // 2026-12-02T10:00:00Z
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")

    private static func day(_ month: Int, _ day: Int) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    /// A November line; `line` is the units and the line's total proceeds, as "2 for 10 USD".
    private static func sale(
        _ app: AppID, _ dayOfMonth: Int, _ country: String, _ kind: SalesKind, _ line: String
    ) -> SalesEntry {
        let parts = line.split(separator: " ").map(String.init)
        return SalesEntry(day: day(11, dayOfMonth), app: app, country: country, kind: kind,
                          units: Decimal(string: parts[0]) ?? 0, proceeds: Decimal(string: parts[2]) ?? 0,
                          currency: parts[3])
    }

    private static let sales = [
        sale(first, 30, "US", .download, "2 for 10 USD"),
        sale(first, 30, "DE", .purchase, "1 for 4 EUR"),
        sale(first, 26, "GB", .purchase, "1 for 8 GBP"),
        // A refund.
        sale(first, 26, "US", .purchase, "-1 for -5 USD"),
        sale(first, 29, "RU", .purchase, "1 for 300 RUB"),
        sale(first, 29, "RU", .download, "3 for 0 RUB"),
        // Free downloads in a currency the rates do not list are not a missing amount.
        sale(first, 28, "KZ", .download, "1 for 0 KZT"),
        sale(second, 29, "US", .purchase, "1 for 6 USD"),
        // The week before.
        sale(first, 20, "US", .purchase, "1 for 20 USD"),
        sale(AppID(rawValue: "6499999999"), 30, "US", .purchase, "1 for 1000 USD")
    ]

    private static func rates() throws -> CurrencyRates {
        try ECBRatesParser.parse(RatesFixtures.file())
    }

    private func store(
        currency: String = "USD", rates: CurrencyRates? = nil, state: SalesState = .loaded
    ) async -> LiveStore {
        let store = LiveStore(displayCurrency: currency)
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [
                AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true),
                AppSummary(id: Self.second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true)
            ],
            sales: state == .loaded ? Self.sales : [], salesState: state
        ))
        if let rates {
            await store.setRates(rates)
        }
        return store
    }

    private func query(_ range: DateRangePreset = .last7Days, _ filter: StoreFilter = .all) -> MetricQuery {
        MetricQuery(store: filter, range: range, now: Self.now)
    }

    private func revenue(_ overview: OverviewSnapshot) throws -> KPI {
        try #require(overview.kpis.first { $0.title == "Net revenue" })
    }

    @Test func theTileSumsEveryKindConvertedAgainstTheWeekBefore() async throws {
        let kpi = try await revenue(store(rates: Self.rates()).overview(query()))
        // 10 USD + 4 EUR (5 USD) + 8 GBP (12.50 USD) − 5 USD refund + 6 USD; 300 RUB left out.
        #expect(kpi.value == .value("$28.50"))
        #expect(kpi.delta == Delta(current: 28.5, previous: 20))
        #expect(kpi.spark.map(\.day) == (25 ... 30).map { Self.day(11, $0) } + [Self.day(12, 1)])
        #expect(kpi.spark.map(\.value) == [0, 7.5, 0, 0, 6, 15, 0])
        #expect(kpi.sub == "Without 1 currency the rates do not list: RUB")
        #expect(kpi.provenance.rows.contains(ProvenanceRow(
            label: "Currency", text: "Converted to USD with European Central Bank reference rates of Dec 1, 2026"
        )))
        #expect(kpi.provenance.rows.contains(ProvenanceRow(label: "Range", text: "Last 7 days")))
        #expect(kpi.provenance.rows.contains(ProvenanceRow(
            label: "Left out", text: "Without 1 currency the rates do not list: RUB"
        )))
    }

    @Test func anotherDisplayCurrencyConvertsEveryAmount() async throws {
        let kpi = try await revenue(store(currency: "EUR", rates: Self.rates()).overview(query()))
        #expect(kpi.value == .value("€22.80"))
        #expect(kpi.spark.map(\.value) == [0, 6, 0, 0, 4.8, 12, 0])
        #expect(kpi.delta == Delta(current: 22.8, previous: 16))
    }

    @Test func everyAmountListedReadsAsProceeds() async throws {
        let kpi = try await revenue(store(rates: Self.rates()).overview(query(.last30Days)))
        #expect(kpi.value == .value("$48.50"))
        #expect(kpi.sub == "Without 1 currency the rates do not list: RUB")
        let without = LiveStore(displayCurrency: "USD")
        await without.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true)],
            sales: Self.sales, salesState: .loaded
        ))
        try await without.setRates(Self.rates())
        let only = try await revenue(without.overview(query()))
        #expect(only.value == .value("$6"))
        #expect(only.sub == "Proceeds after Apple’s commission")
    }

    @Test func withoutRatesTheTileWaits() async throws {
        let store = await store()
        let overview = try await store.overview(query())
        let kpi = try revenue(overview)
        #expect(kpi.value == .waiting("Waiting for exchange rates"))
        #expect(kpi.delta == nil)
        #expect(kpi.spark.isEmpty)
        #expect(overview.pulse.allSatisfy { $0.netRevenue == .waiting("Waiting for exchange rates") })
        #expect(overview.pulse.allSatisfy { $0.trend.isEmpty })
        let product = try await store.product(Self.first, query())
        #expect(product.countries.isEmpty)
        #expect(product.provenance["countries"]?.rows.last == ProvenanceRow(
            label: "Currency", text: "Waiting for exchange rates"
        ))
    }

    @Test(arguments: [
        (SalesState.noVendorNumber, "Add your vendor number in Sources › App Store Connect › Edit…"),
        (.notAllowed, "This key cannot read sales reports. Keys with the Admin, Finance or Sales role can. "
            + "To use another key, disconnect and connect again.")
    ])
    func missingSalesSayWhy(state: SalesState, sentence: String) async throws {
        let store = try await store(rates: Self.rates(), state: state)
        let overview = try await store.overview(query())
        let kpi = try revenue(overview)
        #expect(kpi.value == .notAvailable(from: .appStoreConnect))
        #expect(kpi.sub == sentence)
        #expect(kpi.provenance.rows == [ProvenanceRow(label: "Source", text: sentence)])
        #expect(overview.pulse.allSatisfy { $0.netRevenue == .notAvailable(from: .appStoreConnect) })
        let product = try await store.product(Self.first, query())
        #expect(product.countries.isEmpty)
        #expect(product.provenance["countries"]?.rows == [ProvenanceRow(label: "Source", text: sentence)])
    }

    @Test func pulseShowsEachAppsRevenueAndTrend() async throws {
        let pulse = try await store(rates: Self.rates()).overview(query()).pulse
        #expect(pulse.map(\.netRevenue) == [
            .value(Money(amount: Decimal(string: "22.5") ?? 0, currencyCode: "USD")),
            .value(Money(amount: 6, currencyCode: "USD"))
        ])
        #expect(pulse.first?.trend.map(\.value) == [0, 7.5, 0, 0, 0, 15, 0])
        #expect(pulse.last?.trend.map(\.value) == [0, 0, 0, 0, 6, 0, 0])
    }

    @Test func countriesGoByRevenueThenDownloads() async throws {
        let product = try await store(rates: Self.rates()).product(Self.first, query())
        #expect(product.countries.map(\.country) == [
            "United Kingdom", "United States", "Germany", "Russia", "Kazakhstan"
        ])
        #expect(product.countries.map(\.id) == ["gb", "us", "de", "ru", "kz"])
        #expect(product.countries.map(\.downloads) == [0, 2, 0, 3, 1])
        // Russia's 300 RUB cannot be converted, so its revenue is not a misleading zero.
        #expect(product.countries.map { $0.netRevenue?.amount } == [Decimal(string: "12.5"), 5, 5, nil, 0])
        #expect(product.countries.allSatisfy { ($0.netRevenue?.currencyCode ?? "USD") == "USD" && $0.toPaid == nil })
        let rows = try #require(product.provenance["countries"]?.rows)
        #expect(rows.contains(ProvenanceRow(label: "To paid", text: "Not available from App Store Connect")))
        #expect(rows.contains(ProvenanceRow(label: "Left out", text: "Without 1 currency the rates do not list: RUB")))
    }

    @Test func aFilterWithoutTheAppStoreShowsNoRevenue() async throws {
        let store = try await store(rates: Self.rates())
        let overview = try await store.overview(query(.last7Days, .only(.googlePlay)))
        #expect(try revenue(overview).value == .notAvailable(from: .appStoreConnect))
        #expect(overview.pulse.isEmpty)
    }
}
