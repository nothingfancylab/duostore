import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The join of a Google Play app with an App Store app, made when the store is read.
struct LiveStoreJoinTests {
    private static let now = Date(timeIntervalSince1970: 1_796_119_200)
    private static let appStoreID = AppID(rawValue: "6400000301")
    private static let package = AppID(rawValue: "example.pebblemoss")

    private static func appStore(bundleIDs: [AppID: String]? = [appStoreID: "example.pebblemoss"]) -> SourceSnapshot {
        SourceSnapshot(
            apps: [AppSummary(id: appStoreID, name: "Pebble Moss", tint: .violet, listings: [
                StoreListing(store: .appStore, version: "3.0", status: .rejected)
            ], isPinned: true)],
            bundleIDs: bundleIDs
        )
    }

    private static func play(name: String = package.rawValue) -> SourceSnapshot {
        SourceSnapshot(
            apps: [AppSummary(id: package, name: name, tint: .lime, listings: [], isPinned: false,
                              unlistedStores: [.googlePlay])],
            reviews: [Review(
                id: ReviewID(rawValue: "example.pebblemoss/g1"), app: package, store: .googlePlay, version: "3.0",
                country: "", language: "English", stars: 2, author: "Reader", date: now, title: nil, body: "Slow",
                translation: nil, reply: nil, state: .needsReply
            )]
        )
    }

    private static func stored(_ kind: SourceKind, _ snapshot: SourceSnapshot) -> StoredSource {
        StoredSource(kind: kind, lastSync: now, snapshot: snapshot, sentReplies: [:], cache: nil, rates: nil,
                     ratings: nil)
    }

    @Test func aGooglePlayOnlyFilterShowsNoAppStoreReleaseOrRating() async throws {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: Self.appStore())
        await store.replace(.googlePlay, with: Self.play())
        let all = try await store.overview(MetricQuery(store: .all, range: .last7Days, now: Self.now))
        #expect(all.attention.contains { $0.id.hasPrefix("release-") })
        let play = try await store.overview(MetricQuery(store: .only(.googlePlay), range: .last7Days, now: Self.now))
        #expect(!play.attention.contains { $0.id.hasPrefix("release-") })
        #expect(play.pulse.map(\.app.id) == [Self.appStoreID])
        #expect(play.pulse.first?.rating == nil)
        let appStore = try await store.overview(MetricQuery(store: .only(.appStore), range: .last7Days, now: Self.now))
        #expect(appStore.pulse.first?.toReply == 0)
    }

    @Test func storedSnapshotsFromBeforeTheJoinStillLoad() async throws {
        // An App Store Connect file from before bundle IDs were kept: no join, both apps as they were.
        let older = LiveStore()
        await older.restore(
            .appStoreConnect,
            Self.stored(.appStoreConnect, Self.appStore(bundleIDs: nil)),
            generation: 0
        )
        await older.restore(.googlePlay, Self.stored(.googlePlay, Self.play()), generation: 0)
        #expect(try await older.apps().map(\.id) == [Self.appStoreID, Self.package])

        // The files as this version and the one before write them, read back: joined when read.
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let store = LiveStore()
        for (kind, snapshot) in [(SourceKind.appStoreConnect, Self.appStore()), (.googlePlay, Self.play())] {
            let data = try encoder.encode(Self.stored(kind, snapshot))
            try await store.restore(kind, decoder.decode(StoredSource.self, from: data), generation: 0)
        }
        let apps = try await store.apps()
        #expect(apps.map(\.id) == [Self.appStoreID])
        #expect(apps.first?.name == "Pebble Moss")
        #expect(apps.first?.tint == .violet)
        #expect(await store.stored(.googlePlay)?.snapshot == Self.play())
    }

    @Test func androidStreamsAndAdAppsMatchTheJoinedApp() async {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: Self.appStore())
        await store.replace(.googlePlay, with: Self.play())
        let stream = AnalyticsStream(id: "s2", name: "Android", platform: "Android", appID: Self.package.rawValue)
        #expect(await store.matchedApp(stream) == Self.appStoreID)
        let adApp = AdMobApp(appID: "ca-app-pub-0000000000000000~0000000001", name: "Pebble Moss",
                             platform: "ANDROID", storeID: Self.package.rawValue)
        #expect(await store.matchedApp(adApp) == Self.appStoreID)
        try? await store.setPinned([])
        #expect(await store.stored(.googlePlay)?.snapshot.apps.first?.isPinned == false)
        try? await store.setPinned([Self.appStoreID])
        #expect(await store.stored(.googlePlay)?.snapshot.apps.first?.isPinned == true)
    }

    /// The app page and `get_app_metrics` of an app on both stores: App Store figures never stand under Google Play.
    @Test func theStoreFilterPicksTheAppPagesFigures() async throws {
        let store = LiveStore(displayCurrency: "USD")
        let day = UTCDays.start(of: Self.now).addingTimeInterval(-2 * 86400)
        var appStore = Self.appStore()
        appStore.previousVersions = [Self.appStoreID: "2.9"]
        appStore.salesState = .loaded
        appStore.sales = [SalesEntry(day: day, app: Self.appStoreID, country: "US", kind: .download, units: 6,
                                     proceeds: 0, currency: "USD")]
        appStore.analytics = [Self.appStoreID: AppAnalytics(state: .loaded(through: day), entries: [
            AnalyticsEntry(day: day, event: .pageView, sourceType: "App Store search", counts: 24,
                           pageType: "Product page")
        ], firstDay: day, lastDay: day)]
        await store.replace(.appStoreConnect, with: appStore)
        await store.replace(.googlePlay, with: Self.play())
        try await store.setRates(ECBRatesParser.parse(RatesFixtures.file()))
        await store.replace(.adMob, with: SourceSnapshot(adMob: AdMobData(
            currency: "USD", timeZone: "UTC",
            apps: [
                AdMobApp(appID: "a1", name: "Pebble Moss", platform: "IOS", storeID: Self.appStoreID.rawValue),
                AdMobApp(appID: "a2", name: "Pebble Moss", platform: "ANDROID", storeID: Self.package.rawValue)
            ],
            days: [AdMobDayRow(day: day, appID: "a1", earningsMicros: 5_000_000, impressions: 50),
                   AdMobDayRow(day: day, appID: "a2", earningsMicros: 2_000_000, impressions: 20)]
        )))
        func page(_ filter: StoreFilter) async throws -> ProductSnapshot {
            try await store.product(Self.appStoreID, MetricQuery(store: filter, range: .last7Days, now: Self.now))
        }

        for filter in [StoreFilter.all, .only(.appStore)] {
            let page = try await page(filter)
            #expect(page.funnel.prefix(2).map(\.value) == [.value(24), .value(6)])
            #expect(page.countries.count == 1 && page.traffic.count == 1)
            #expect(page.health.current == "3.0" && page.health.previous == "2.9")
            #expect(page.ads?.impressions == (filter == .all ? 70 : 50))
            // One day of the range has page views; the screen says which.
            #expect(page.pageViewDays == day ... day)
        }
        let play = try await page(.only(.googlePlay))
        #expect(play.funnel.prefix(2).map(\.value) == [
            .notAvailable(from: .googlePlay), .notAvailable(from: .googlePlay)
        ])
        #expect(play.countries.isEmpty && play.traffic.isEmpty)
        #expect(play.health.current == nil && play.health.previous == nil)
        #expect(play.health.rows.first?.current == .notAvailable(from: .googlePlay))
        #expect(play.analytics == nil && play.impressions == nil && play.pageTypes == nil)
        #expect(play.pageViewDays == nil)
        #expect(play.ads?.impressions == 20)
        #expect(play.provenance["funnel"]?.rows.first?.text == "Not available from Google Play")
    }

    /// Over MCP too, App Store numbers are never the answer to a question about Google Play.
    @Test func anAppStoreOnlyAppHasNothingUnderGooglePlay() async throws {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: Self.appStore())
        let play = try await store.product(
            Self.appStoreID, MetricQuery(store: .only(.googlePlay), range: .last7Days, now: Self.now)
        )
        #expect(play.funnel.prefix(2).allSatisfy { $0.value == .notAvailable(from: .googlePlay) })
        #expect(play.health.current == nil && play.analytics == nil && play.countries.isEmpty)
        let own = try await store.product(Self.appStoreID, MetricQuery(store: .all, range: .last7Days, now: Self.now))
        #expect(own.health.current == "3.0")
    }

    @Test func aGooglePlayNameFoundEarlierIsKeptWhenTheSourceGivesOnlyThePackage() async {
        let store = LiveStore()
        await store.replace(.googlePlay, with: Self.play(name: "Pebble Moss"))
        await store.replace(.googlePlay, with: Self.play())
        #expect(await store.stored(.googlePlay)?.snapshot.apps.first?.name == "Pebble Moss")
    }
}
