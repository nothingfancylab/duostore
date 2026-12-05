@testable import DuostoreCore
import Testing

struct ModelTests {
    private func app(_ listings: [StoreListing]) -> AppSummary {
        AppSummary(id: AppID(rawValue: "a"), name: "Sample", tint: .lime, listings: listings, isPinned: false)
    }

    @Test func worstStatusPicksProblem() {
        let summary = app([
            StoreListing(store: .appStore, version: "1.0", status: .live),
            StoreListing(store: .googlePlay, version: "1.1", status: .rejected),
            StoreListing(store: .appStore, version: "1.2", status: .waitingForReview)
        ])
        #expect(summary.worstStatus.level == .problem)
        #expect(summary.worstStatus.sentence == "Google Play 1.1 was rejected")
    }

    @Test func waitingSentence() {
        let summary = app([StoreListing(store: .appStore, version: "2.4.1", status: .waitingForReview)])
        #expect(summary.worstStatus.level == .warning)
        #expect(summary.worstStatus.sentence == "App Store 2.4.1 is waiting for review")
    }

    @Test func allLive() {
        let both = app([
            StoreListing(store: .appStore, version: "1.0", status: .live),
            StoreListing(store: .googlePlay, version: "1.0", status: .live)
        ])
        #expect(both.worstStatus.level == .ok)
        #expect(both.worstStatus.sentence == "live on both stores")
        let one = app([StoreListing(store: .googlePlay, version: "1.0", status: .live)])
        #expect(one.worstStatus.sentence == "live on Google Play")
    }

    @Test func noListings() {
        #expect(app([]).worstStatus == StatusSentence(level: .inactive, sentence: "not on any store yet"))
        #expect(app([]).stores.isEmpty)
    }

    @Test func aStoreWithoutAListingIsAStoreButNoStatus() {
        var play = app([])
        play.unlistedStores = [.googlePlay]
        #expect(play.stores == [.googlePlay])
        #expect(play.worstStatus == StatusSentence(
            level: .inactive,
            sentence: "on Google Play, release status not read"
        ))
        let both = AppSummary(
            id: AppID(rawValue: "b"), name: "Sample", tint: .lime,
            listings: [StoreListing(store: .appStore, version: "1.0", status: .live)], isPinned: false,
            unlistedStores: [.googlePlay, .appStore]
        )
        #expect(both.stores == [.appStore, .googlePlay])
        #expect(both.worstStatus.sentence == "live on App Store")
    }

    @Test func sourceKindFlags() {
        #expect(SourceKind.googleAds.isInFirstRelease == false)
        #expect(SourceKind.appleSearchAds.isInFirstRelease == false)
        #expect(SourceKind.crashlytics.isInFirstRelease == false)
        #expect(SourceKind.revenueCat.isInFirstRelease == true)
        #expect(SourceKind.adMob.group == .revenueAndAds)
        #expect(SourceKind.googlePlay.group == .stores)
        #expect(SourceKind.crashlytics.group.title == "Analytics and crashes")
    }

    @Test func labels() {
        #expect(ReleaseStatus.waitingForReview.label == "Waiting for review")
        #expect(StoreFilter.all.topBarLabel == "All platforms")
        #expect(StoreFilter.only(.appStore).cardLabel == "App Store")
        #expect(DateRangePreset.thisMonth.label == "This month")
        #expect(SyncState.cached.label == "Showing cached data")
        #expect(AppTint.allCases.count == 7)
    }

    @Test func availabilityEquatable() {
        #expect(Availability<String>.value("a") == .value("a"))
        #expect(Availability<String>.notConnected(.adMob) != .waiting("x"))
        #expect(Availability<String>.notAvailable(from: .appStoreConnect) != .notConnected(.appStoreConnect))
        #expect(Availability<String>.notAvailable(from: .appStoreConnect) == .notAvailable(from: .appStoreConnect))
    }
}
