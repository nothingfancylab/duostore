import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Downloads from sales reports on the overview, the pulse and the product funnel.
struct LiveStoreSalesTests {
    private static let now = Date(timeIntervalSince1970: 1_796_205_600) // 2026-12-02T10:00:00Z
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")

    /// The UTC start of a day in 2026.
    private static func day(_ month: Int, _ day: Int) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    private static func sale(
        _ app: AppID, _ month: Int, _ dayOfMonth: Int, _ units: Decimal, kind: SalesKind = .download,
        country: String = "US"
    ) -> SalesEntry {
        SalesEntry(day: day(month, dayOfMonth), app: app, country: country, kind: kind, units: units, proceeds: 0,
                   currency: "USD")
    }

    private static let sales = [
        sale(first, 11, 30, 10), sale(first, 11, 30, 2, country: "DE"), sale(first, 11, 26, 3),
        sale(first, 11, 20, 4), sale(first, 11, 10, 6), sale(first, 10, 20, 5),
        sale(first, 11, 30, 100, kind: .redownload), sale(first, 11, 30, 40, kind: .update),
        sale(second, 11, 29, 1), sale(AppID(rawValue: "6499999999"), 11, 30, 50)
    ]

    private func store(_ state: SalesState = .loaded) async -> LiveStore {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [
                AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true),
                AppSummary(id: Self.second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true)
            ],
            sales: state == .loaded ? Self.sales : [], salesState: state
        ))
        return store
    }

    private func query(_ range: DateRangePreset, _ filter: StoreFilter = .all) -> MetricQuery {
        MetricQuery(store: filter, range: range, now: Self.now)
    }

    private func downloads(_ overview: OverviewSnapshot) throws -> KPI {
        try #require(overview.kpis.first { $0.title == "Downloads" })
    }

    @Test func sevenDaysSumFirstTimeDownloadsAgainstTheWeekBefore() async throws {
        let overview = try await store().overview(query(.last7Days))
        let kpi = try downloads(overview)
        #expect(overview.kpis.map(\.title) == ["Net revenue", "Active subscribers", "Downloads", "Average rating"])
        #expect(kpi.value == .value("16"))
        #expect(kpi.delta == Delta(current: 16, previous: 4))
        #expect(kpi.sub == "First-time downloads")
        #expect(kpi.spark.map(\.day) == (25 ... 30).map { Self.day(11, $0) } + [Self.day(12, 1)])
        #expect(kpi.spark.map(\.value) == [0, 3, 0, 0, 1, 12, 0])
        #expect(kpi.provenance.rows.first == ProvenanceRow(
            label: "Source",
            text: "App Store Connect daily sales reports"
        ))
        #expect(kpi.provenance.rows.contains(ProvenanceRow(label: "Range", text: "Last 7 days")))
        // Revenue waits for exchange rates and the rating for ratings; subscribers are not available.
        #expect(overview.kpis.first?.value == .waiting("Waiting for exchange rates"))
        #expect(overview.kpis.last?.value == .waiting("Waiting for ratings"))
        for other in overview.kpis where !["Downloads", "Net revenue", "Average rating"].contains(other.title) {
            #expect(other.value == .notAvailable(from: .appStoreConnect))
        }
    }

    @Test func thirtyDaysHaveOnePointPerDay() async throws {
        let kpi = try await downloads(store().overview(query(.last30Days)))
        #expect(kpi.value == .value("26"))
        #expect(kpi.delta == Delta(current: 26, previous: 5))
        #expect(kpi.spark.count == 30)
        #expect(kpi.spark.first?.day == Self.day(11, 2))
        #expect(kpi.spark.last?.day == Self.day(12, 1))
        #expect(kpi.spark.map(\.value).reduce(0, +) == 26)
    }

    /// A day's report arrives the next day, so on the 1st the month has no day yet.
    @Test func thisMonthOnTheFirstHasNoDayYet() async throws {
        let first = MetricQuery(store: .all, range: .thisMonth, now: Self.now.addingTimeInterval(-86400))
        let kpi = try await downloads(store().overview(first))
        #expect(kpi.spark.isEmpty)
        #expect(kpi.value == .value("0"))
    }

    @Test func thisMonthStopsAtYesterday() async throws {
        let kpi = try await downloads(store().overview(query(.thisMonth)))
        #expect(kpi.spark.map(\.day) == [Self.day(12, 1)])
        #expect(kpi.value == .value("0"))
        #expect(kpi.delta == Delta(current: 0, previous: 12))
    }

    @Test func pulseAndFunnelShowEachAppsDownloads() async throws {
        let store = await store()
        let pulse = try await store.overview(query(.last7Days)).pulse
        #expect(pulse.map(\.downloads) == [.value(15), .value(1)])
        #expect(pulse.allSatisfy { $0.netRevenue == .waiting("Waiting for exchange rates") })
        let product = try await store.product(Self.first, query(.last7Days))
        #expect(product.funnel.map(\.title) == ["Store page views", "Downloads", "Trial starts", "Paid"])
        #expect(product.funnel.map(\.value) == [
            .notAvailable(from: .appStoreConnect), .value(15), .notAvailable(from: .appStoreConnect),
            .notAvailable(from: .appStoreConnect)
        ])
        #expect(product.funnel.allSatisfy { $0.ofPrevious == nil })
        #expect(product.provenance["funnel"]?.rows.first?.label == "Downloads")
        #expect(product.countries.isEmpty)
    }

    @Test(arguments: [
        (SalesState.noVendorNumber, "Add your vendor number in Sources › App Store Connect › Edit…"),
        (.notAllowed, "This key cannot read sales reports. Keys with the Admin, Finance or Sales role can. "
            + "To use another key, disconnect and connect again.")
    ])
    func missingSalesSayWhy(state: SalesState, sentence: String) async throws {
        let store = await store(state)
        let overview = try await store.overview(query(.last7Days))
        let kpi = try downloads(overview)
        #expect(kpi.value == .notAvailable(from: .appStoreConnect))
        #expect(kpi.sub == sentence)
        #expect(kpi.delta == nil)
        #expect(kpi.spark.isEmpty)
        #expect(kpi.provenance.rows == [ProvenanceRow(label: "Source", text: sentence)])
        #expect(overview.pulse.allSatisfy { $0.downloads == .notAvailable(from: .appStoreConnect) })
        let product = try await store.product(Self.first, query(.last7Days))
        #expect(product.funnel.allSatisfy { $0.value == .notAvailable(from: .appStoreConnect) })
        #expect(product.provenance["funnel"]?.rows.first == ProvenanceRow(label: "Downloads", text: sentence))
    }

    @Test func aFilterWithoutTheAppStoreShowsNoDownloads() async throws {
        let kpi = try await downloads(store().overview(query(.last7Days, .only(.googlePlay))))
        #expect(kpi.value == .notAvailable(from: .appStoreConnect))
        #expect(kpi.sub == "Not available from App Store Connect")
    }
}
