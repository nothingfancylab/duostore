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

    @Test func aGooglePlayNameFoundEarlierIsKeptWhenTheSourceGivesOnlyThePackage() async {
        let store = LiveStore()
        await store.replace(.googlePlay, with: Self.play(name: "Pebble Moss"))
        await store.replace(.googlePlay, with: Self.play())
        #expect(await store.stored(.googlePlay)?.snapshot.apps.first?.name == "Pebble Moss")
    }
}
