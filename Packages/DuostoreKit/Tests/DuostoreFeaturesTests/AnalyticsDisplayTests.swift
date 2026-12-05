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
                             netRevenue: .notAvailable(from: .appStoreConnect),
                             adSpend: .notAvailable(from: .appStoreConnect),
                             roas: .notAvailable(from: .appStoreConnect), share: 0.7, pageViews: 1234)
        #expect(ProductModel.trafficSentence(row) == "1,234 page views, 70% of page views")
        #expect(row.measure == 1234)
        #expect(ProductModel.trafficCountsPageViews([row]))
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
        #expect(AnalyticsState.waiting(requested: day).sentence
            == "Requested on Nov 30, 2026. Apple delivers the first data in 1–2 days.")
        #expect(AnalyticsState.notRequested.sentence.contains("Admin role"))
        #expect(AnalyticsState.notRequested.canRequest && AnalyticsState.stopped.canRequest)
        #expect(!AnalyticsState.waiting(requested: nil).canRequest)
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
