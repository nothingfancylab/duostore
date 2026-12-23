import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Page views, impressions and traffic sources from analytics on the product and the overview.
struct LiveStoreAnalyticsTests {
    private static let now = Date(timeIntervalSince1970: 1_796_205_600) // 2026-12-02T10:00:00Z
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")

    private static func day(_ month: Int, _ day: Int) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    private static func views(_ dayOfMonth: Int, _ source: String, _ counts: Double) -> AnalyticsEntry {
        AnalyticsEntry(day: day(11, dayOfMonth), event: .pageView, sourceType: source, counts: counts,
                       pageType: "Product page")
    }

    private static func download(_ dayOfMonth: Int, _ units: Decimal) -> SalesEntry {
        SalesEntry(day: day(11, dayOfMonth), app: first, country: "US", kind: .download, units: units, proceeds: 0,
                   currency: "USD")
    }

    /// Analytics from Nov 25 to Dec 1; sales on Nov 20 (not covered) and Nov 30.
    private func store(second state: AnalyticsState = .waiting(requested: nil)) async -> LiveStore {
        let store = LiveStore()
        let analytics = AppAnalytics(
            state: .loaded(through: Self.day(12, 1)),
            entries: [
                Self.views(30, "App Store search", 60), Self.views(29, "Web referrer", 30),
                Self.views(26, "app store search", 10),
                AnalyticsEntry(day: Self.day(11, 30), event: .impression, sourceType: "App Store browse", counts: 900)
            ],
            firstDay: Self.day(11, 25), lastDay: Self.day(12, 1)
        )
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [
                AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true),
                AppSummary(id: Self.second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true)
            ],
            sales: [Self.download(20, 50), Self.download(30, 20)], salesState: .loaded,
            analytics: [Self.first: analytics, Self.second: AppAnalytics(state: state)]
        ))
        return store
    }

    private func query(_ range: DateRangePreset) -> MetricQuery {
        MetricQuery(store: .all, range: range, now: Self.now)
    }

    @Test func funnelHasPageViewsAndDownloadsOfThemOverTheCoveredDaysOnly() async throws {
        let product = try await store().product(Self.first, query(.last30Days))
        #expect(product.funnel.map(\.title) == ["Product page views", "Downloads", "Trial starts", "Paid"])
        #expect(product.funnel[0].value == .value(100))
        #expect(product.funnel[1].value == .value(70))
        // 20 downloads on covered days (Nov 20 is before the first file) over 100 page views.
        #expect(product.funnel[1].ofPrevious == 0.2)
        #expect(product.impressions == 900)
        #expect(product.analytics == .loaded(through: Self.day(12, 1)))
        let coverage = product.provenance["traffic"]?.rows.first { $0.label == "Coverage" }
        #expect(coverage?.text == "From Nov 25 on only: Apple keeps report files 35 days and has data only "
            + "from the request on")
    }

    @Test func aRangePastTheNewestFileSaysTheLaterDaysAreNotDeliveredYet() async throws {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
            analytics: [Self.first: AppAnalytics(state: .loaded(through: Self.day(11, 29)),
                                                 entries: [Self.views(28, "App Store search", 5)],
                                                 firstDay: Self.day(11, 1), lastDay: Self.day(11, 29))]
        ))
        let product = try await store.product(Self.first, query(.last7Days))
        let coverage = product.provenance["traffic"]?.rows.first { $0.label == "Coverage" }
        #expect(coverage?.text == "Through Nov 29 only: Apple has not delivered a report for the later days yet")
    }

    @Test func moreDownloadsThanPageViewsNeverGoAboveOne() async throws {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
            sales: [Self.download(30, 20)], salesState: .loaded,
            analytics: [Self.first: AppAnalytics(state: .loaded(through: Self.day(12, 1)),
                                                 entries: [Self.views(30, "App Store search", 5)],
                                                 firstDay: Self.day(11, 1), lastDay: Self.day(12, 1))]
        ))
        let product = try await store.product(Self.first, query(.last7Days))
        #expect(product.funnel[1].ofPrevious == 1)
        #expect(product.provenance["traffic"]?.rows.contains { $0.label == "Coverage" } == false)
    }

    @Test func trafficRowsArePageViewsBySourceMostFirst() async throws {
        let product = try await store().product(Self.first, query(.last30Days))
        #expect(product.traffic.map(\.source) == ["App Store search", "Web referrer"])
        #expect(product.traffic.map(\.pageViews) == [70, 30])
        #expect(product.traffic.map(\.share) == [0.7, 0.3])
        #expect(product.traffic.allSatisfy { $0.netRevenue == .notAvailable(from: .appStoreConnect) })
    }

    @Test func pageTypesSplitThePageViewsAndAddUpToTheirTotal() async throws {
        func view(_ type: String?, _ source: String, _ counts: Double) -> AnalyticsEntry {
            AnalyticsEntry(day: Self.day(11, 30), event: .pageView, sourceType: source, counts: counts, pageType: type)
        }
        let entries = [
            view("Media view", "Unavailable", 900), view("Developer page", "App Store browse", 4),
            view(nil, "Unavailable", 2), view("Store sheet", "App Store search", 30),
            view("Product page", "Web referrer", 5), view("product page", "App Store search", 40),
            view("", "Web referrer", 3), view("Store sheet", "app store search", 10),
            AnalyticsEntry(day: Self.day(11, 30), event: .impression, sourceType: "App Store browse", counts: 900,
                           pageType: "Store sheet")
        ]
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
            sales: [Self.download(30, 18)], salesState: .loaded,
            analytics: [Self.first: AppAnalytics(state: .loaded(through: Self.day(12, 1)), entries: entries,
                                                 firstDay: Self.day(11, 1), lastDay: Self.day(12, 1))]
        ))
        let product = try await store.product(Self.first, query(.last7Days))
        #expect(product.pageTypes == [
            PageTypeViews(pageType: "Media view", pageViews: 900, sources: [
                .init(source: "Unavailable", pageViews: 900)
            ]),
            PageTypeViews(pageType: "Product page", pageViews: 45, sources: [
                .init(source: "App Store search", pageViews: 40), .init(source: "Web referrer", pageViews: 5)
            ]),
            PageTypeViews(pageType: "Store sheet", pageViews: 40, sources: [
                .init(source: "App Store search", pageViews: 40)
            ]),
            PageTypeViews(pageType: "Not given", pageViews: 5, sources: [
                .init(source: "Web referrer", pageViews: 3), .init(source: "Unavailable", pageViews: 2)
            ]),
            PageTypeViews(pageType: "Developer page", pageViews: 4, sources: [
                .init(source: "App Store browse", pageViews: 4)
            ])
        ])
        // Product pages in the App Store and, as a store sheet, in other apps.
        #expect(product.funnel[0].value == .value(85))
        #expect(product.impressions == 900)
        #expect(product.traffic.map(\.source) == ["App Store search", "Web referrer"])
        #expect(product.traffic.map(\.pageViews) == [80, 5])
        // Any of the 5 views without a page type can be of a product page, so there is no share.
        #expect(product.funnel[1].ofPrevious == nil)
        #expect(product.provenance["funnel"]?.rows.contains(ProvenanceRow(
            label: "Page views to downloads", text: "No share while some page views have no page type"
        )) == true)
        for card in ["funnel", "traffic"] {
            #expect(product.provenance[card]?.rows.contains(ProvenanceRow(
                label: "Not counted", text: "5 page views without a page type"
            )) == true)
        }
    }

    @Test func onlyProductPagesCountTowardsTheDownloadShare() async throws {
        let product = try await product(viewed: [("Media view", 900), ("Product page", 60), ("Store sheet", 40)])
        #expect(product.funnel[0].value == .value(100))
        #expect(product.funnel[1].ofPrevious == 0.18)
        #expect(product.provenance["funnel"]?.rows.contains { $0.label == "Not counted" } == false)
    }

    @Test func otherPagesOnlyAreNoProductPageViewsAndUntypedOnesAreUnknown() async throws {
        let media = try await product(viewed: [("Media view", 900)])
        #expect(media.funnel[0].value == .value(0))
        #expect(media.funnel[1].ofPrevious == nil)
        #expect(media.traffic.isEmpty)
        let untyped = try await product(viewed: [(nil, 900)])
        #expect(untyped.funnel[0].value == .notAvailable(from: .appStoreConnect))
        #expect(untyped.traffic.isEmpty)
        // No product page among the typed views, but the untyped ones can be: not zero.
        let mixed = try await product(viewed: [("Media view", 900), (nil, 100)])
        #expect(mixed.funnel[0].value == .notAvailable(from: .appStoreConnect))
    }

    /// 18 downloads and these page views, by page type, on Nov 30.
    private func product(viewed: [(type: String?, counts: Double)]) async throws -> ProductSnapshot {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true)],
            sales: [Self.download(30, 18)], salesState: .loaded,
            analytics: [Self.first: AppAnalytics(state: .loaded(through: Self.day(12, 1)), entries: viewed.map {
                AnalyticsEntry(day: Self.day(11, 30), event: .pageView, sourceType: "App Store search",
                               counts: $0.counts, pageType: $0.type)
            }, firstDay: Self.day(11, 1), lastDay: Self.day(12, 1))]
        ))
        return try await store.product(Self.first, query(.last7Days))
    }

    @Test func withoutPageViewFiguresThereAreNoPageTypes() async throws {
        let product = try await store().product(Self.second, query(.last30Days))
        #expect(product.pageTypes == nil)
    }

    @Test func withoutAnalyticsTheCardsExplainTheState() async throws {
        let product = try await store().product(Self.second, query(.last30Days))
        #expect(product.traffic.isEmpty)
        #expect(product.funnel[0].value == .notAvailable(from: .appStoreConnect))
        #expect(product.funnel[1].ofPrevious == nil)
        #expect(product.analytics == .waiting(requested: nil))
        #expect(product.provenance["traffic"]?.rows.first?.text == AnalyticsState.waiting(requested: nil)
            .sentence(now: Self.now))
    }

    @Test func oneAttentionRowWhenAnyAppIsNotRequested() async throws {
        let off = try await store(second: .notRequested).overview(query(.last30Days))
        #expect(off.attention.filter { $0.id == "analytics-off" }.count == 1)
        #expect(off.attention.first { $0.id == "analytics-off" }?.target == .sources)
        let waiting = try await store().overview(query(.last30Days))
        #expect(!waiting.attention.contains { $0.id == "analytics-off" })
        let playOnly = try await store(second: .notRequested).overview(
            MetricQuery(store: .only(.googlePlay), range: .last30Days, now: Self.now)
        )
        #expect(!playOnly.attention.contains { $0.id == "analytics-off" })
    }

    @Test func combinedWaitingIsTheOldestKnownRequestInAnyOrder() {
        let undated = AnalyticsState.waiting(requested: nil)
        let older = AnalyticsState.waiting(requested: Self.day(11, 20))
        let newer = AnalyticsState.waiting(requested: Self.day(11, 30))
        #expect(AnalyticsState.combined([undated, newer]) == newer)
        #expect(AnalyticsState.combined([newer, undated]) == newer)
        #expect(AnalyticsState.combined([older, newer]) == older)
        #expect(AnalyticsState.combined([newer, older]) == older)
        #expect(AnalyticsState.combined([undated]) == undated)
    }

    @Test func combinedStateShowsWhatNeedsThePersonFirst() {
        let loaded = AnalyticsState.loaded(through: Self.day(11, 30))
        #expect(AnalyticsState.combined([]) == nil)
        #expect(AnalyticsState.combined([loaded, .notRequested, .stopped]) == .notRequested)
        #expect(AnalyticsState.combined([.waiting(requested: nil), loaded]) == loaded)
        #expect(AnalyticsState.combined([loaded, .waiting(requested: nil), .unreadable]) == .unreadable)
        #expect(AnalyticsState.combined([loaded, .loaded(through: Self.day(11, 20))]) == .loaded(through: Self.day(
            11,
            20
        )))
        #expect(AnalyticsState.combined([.notRequested, .notAllowed]) == .notAllowed)
    }
}
