import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The stores and sources each overview tile covers.
extension LiveStoreStoreReportTests {
    @Test func overviewKPIsCarryCoverage() async throws {
        let store = try await appStoreStore()
        let overview = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.at(12, 2)))
        let covers = Dictionary(uniqueKeysWithValues: overview.kpis.map { ($0.title, $0.covers) })
        let appStore = Coverage(stores: [.appStore], sources: [.appStoreConnect])
        #expect(covers["Downloads"] == appStore)
        #expect(covers["Net revenue"] == appStore)
        #expect(covers["Average rating"] == Coverage(stores: [.appStore], sources: []))
        // RevenueCat is not connected.
        #expect(covers["Active subscribers"] == Coverage.none)
    }

    @Test func netRevenueCoverageNamesGooglePlayOnlyWhenItsEarningsAreInTheRange() async throws {
        let store = try await playStore()
        let both = Coverage(stores: [.appStore, .googlePlay], sources: [.appStoreConnect, .googlePlay])
        let inRange = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.at(12, 6)))
        #expect(inRange.kpis.first { $0.title == "Net revenue" }?.covers == both)
        let after = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.at(12, 20)))
        #expect(after.kpis.first { $0.title == "Net revenue" }?.covers
            == Coverage(stores: [.appStore], sources: [.appStoreConnect]))
        // Google Play alone waits for its earnings report: no value, no coverage.
        let waiting = try await store.overview(
            MetricQuery(store: .only(.googlePlay), range: .last7Days, now: Self.at(12, 20))
        )
        #expect(waiting.kpis.first { $0.title == "Net revenue" }?.covers == Coverage.none)
    }

    @Test func netRevenueCoverageSurvivesAdMob() async throws {
        let store = try await appStoreStore()
        await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
            currency: "USD", timeZone: "America/Los_Angeles",
            apps: [AdMobApp(appID: "ca-app-pub-0000000000000000~0000000001", name: "Kiln", platform: "IOS",
                            storeID: Self.kiln.rawValue)],
            days: [AdMobDayRow(day: Self.day(11, 30), appID: "ca-app-pub-0000000000000000~0000000001",
                               earningsMicros: 1_000_000, impressions: 100)]
        )))
        let overview = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.at(12, 2)))
        let revenue = try #require(overview.kpis.first { $0.title == "Net revenue" })
        #expect(revenue.note.contains("ads (estimated)"))
        #expect(revenue.covers == Coverage(stores: [.appStore], sources: [.appStoreConnect]))
    }

    @Test func subscribersCoverRevenueCatOnceSynced() async throws {
        let store = LiveStore()
        await store.replace(.revenueCat, with: SourceSnapshot(subscriptions: RevenueCatMetrics(
            projectID: "proj0001", projectName: "Example", currency: "USD",
            metrics: [RevenueCatMetric(id: "active_subscriptions", name: "Active Subscriptions", value: 12,
                                       period: "P0D", updatedAt: Self.at(12, 1))]
        )))
        let overview = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.at(12, 2)))
        #expect(overview.kpis.first { $0.title == "Active subscribers" }?.covers
            == Coverage(stores: [], sources: [.revenueCat]))
    }
}
