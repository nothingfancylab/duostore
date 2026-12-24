import DuostoreCore
@testable import DuostoreFeatures
import Foundation
import Testing

/// What the product cards and the Sources row show for Apple's analytics reports.
@MainActor
struct AnalyticsDisplayTests {
    private static let app = AppSummary(id: AppID(rawValue: "6400000001"), name: "Plumeroot", tint: .lime,
                                        listings: [], isPinned: true)

    private func snapshot(_ state: AnalyticsState?) -> ProductSnapshot {
        ProductSnapshot(app: Self.app, funnel: [], health: ReleaseHealth(current: nil, previous: nil, rows: []),
                        traffic: [], countries: [], reviewsWaiting: 0, provenance: [:], analytics: state)
    }

    @Test func aPageViewRowIsReadAsPageViewsOnly() {
        let row = TrafficRow(id: "s", source: "App Store search", downloads: 0,
                             netRevenue: .notAvailable(from: .appStoreConnect), share: 0.7, pageViews: 1234)
        #expect(ProductModel.trafficSentence(row) == "1,234 product page views, 70% of them")
        #expect(row.measure == 1234)
        #expect(ProductModel.trafficCountsPageViews([row]))
    }

    @Test func theTrafficCardSaysNoneOnlyWhenThatIsKnown() {
        func note(_ analytics: AnalyticsState?, _ value: Availability<Double>, _ types: [PageTypeViews]?) -> String {
            ProductModel.trafficNote(ProductSnapshot(
                app: Self.app, funnel: [FunnelStep(title: "Product page views", value: value, ofPrevious: nil)],
                health: ReleaseHealth(current: nil, previous: nil, rows: []), traffic: [], countries: [],
                reviewsWaiting: 0, provenance: [:], analytics: analytics, pageTypes: types
            ))
        }
        let loaded = AnalyticsState.loaded(through: Self.date(11, 30))
        let absent = Availability<Double>.notAvailable(from: .appStoreConnect)
        let untyped = [PageTypeViews(pageType: "Not given", pageViews: 9, sources: [])]
        #expect(note(nil, absent, nil) == "No traffic for this store filter.")
        #expect(note(loaded, absent, nil) == "Apple’s reports do not cover this range.")
        #expect(note(loaded, .value(0), []) == "No product page views in this range.")
        #expect(note(loaded, absent, untyped) == "Apple’s reports do not say which page was viewed in this range.")
    }

    @Test func theFunnelSaysWhichDaysThePageViewsCover() {
        func note(_ days: ClosedRange<Date>?, views: Availability<Double> = .value(40), share: Double?) -> String? {
            ProductModel.funnelNote(ProductSnapshot(
                app: Self.app, funnel: [
                    FunnelStep(title: "Product page views", value: views, ofPrevious: nil),
                    FunnelStep(title: "Downloads", value: .value(12), ofPrevious: share)
                ],
                health: ReleaseHealth(current: nil, previous: nil, rows: []), traffic: [], countries: [],
                reviewsWaiting: 0, provenance: [:], pageViewDays: days
            ))
        }
        let days = Self.date(11, 3) ... Self.date(11, 28)
        #expect(note(days, share: 0.2) == "Page views and the share of them cover Nov 3–Nov 28 only. "
            + "Downloads cover the whole range.")
        #expect(note(days, share: nil) == "Page views cover Nov 3–Nov 28 only. Downloads cover the whole range.")
        #expect(note(Self.date(11, 3) ... Self.date(11, 3), share: nil)
            == "Page views cover Nov 3 only. Downloads cover the whole range.")
        #expect(note(nil, share: 0.2) == nil)
        #expect(note(days, views: .notAvailable(from: .appStoreConnect), share: nil) == nil)
    }

    @Test func theCardsExplainEveryStateButLoaded() {
        let day = Date(timeIntervalSince1970: 1_795_996_800)
        #expect(ProductModel.analyticsNotice(snapshot(nil)) == nil)
        #expect(ProductModel.analyticsNotice(snapshot(.loaded(through: day))) == nil)
        #expect(ProductModel.analyticsNotice(snapshot(.notRequested)) == .notRequested)
        #expect(ProductModel.analyticsNotice(snapshot(.stopped)) == .stopped)
    }

    @Test func sentencesSayWhatHappensAndWhen() {
        let day = Date(timeIntervalSince1970: 1_795_996_800) // 2026-11-30
        #expect(AnalyticsState.waiting(requested: day).sentence(now: day)
            == "Requested on Nov 30, 2026. Apple delivers the first data in 1–2 days.")
        #expect(AnalyticsState.notRequested.sentence(now: day).contains("Admin role"))
        #expect(AnalyticsState.notRequested.canRequest && AnalyticsState.stopped.canRequest)
        #expect(!AnalyticsState.waiting(requested: nil).canRequest)
    }

    @Test func aRequestWithoutDataForMoreThanThreeDaysSaysSo() {
        let requested = Self.date(11, 12)
        let early = "Requested on Nov 12, 2026. Apple delivers the first data in 1–2 days."
        let late = "Requested on Nov 12, 2026. Apple has sent no data yet; an app with very few visits may get none."
        let state = AnalyticsState.waiting(requested: requested)
        #expect(state.sentence(now: Self.date(11, 13)) == early)
        // Three UTC days after the request is not yet "more than 3 days", at any time of that day.
        #expect(state.sentence(now: Self.date(11, 15, hour: 23)) == early)
        #expect(state.sentence(now: Self.date(11, 16)) == late)
        #expect(state.sentence(now: Self.date(11, 28)) == late)
    }

    /// Without a request day there is nothing to count from, so it says from the start that there may be none.
    @Test func aRequestOfUnknownDaySaysThatAQuietAppMayGetNone() {
        #expect(AnalyticsState.waiting(requested: nil).sentence(now: Self.date(11, 28))
            == "Requested. Apple delivers the first data 1–2 days after the request; an app with very few visits "
            + "may get none.")
    }

    private static func date(_ month: Int, _ day: Int, hour: Int = 0) -> Date {
        UTCDays.calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour)) ?? .distantPast
    }

    @Test func onSampleDataTheButtonDoesNothing() async {
        let model = AppModel(scenario: .sample)
        #expect(!model.canRequestAnalytics)
        await model.requestAnalytics()
        #expect(model.analyticsRequestError == nil)
        #expect(!model.isRequestingAnalytics)
    }

    @Test func theSourcesRowExplainsOnlyAConnectedSourceThatNeedsIt() {
        let sources = SourcesModel(app: AppModel(scenario: .sample))
        let connected = SourceStatus(kind: .appStoreConnect, state: .synced, account: "API key · K", lastSync: nil,
                                     detail: nil, apps: [], analytics: .notRequested)
        #expect(sources.analyticsNotice(connected) == .notRequested)
        let none = SourceStatus(kind: .googlePlay, state: .synced, account: nil, lastSync: nil, detail: nil, apps: [])
        #expect(sources.analyticsNotice(none) == nil)
    }
}
