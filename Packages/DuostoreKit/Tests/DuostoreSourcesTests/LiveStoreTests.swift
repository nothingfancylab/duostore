import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

struct LiveStoreTests {
    private static let now = Date(timeIntervalSince1970: 1_796_119_200)
    private static let query = MetricQuery(store: .all, range: .last7Days, now: now)
    private static let asc = SourceKind.appStoreConnect
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")

    private static func review(_ id: String, app: AppID, stars: Int, state: ReviewState, minute: Double) -> Review {
        Review(
            id: ReviewID(rawValue: id), app: app, store: .appStore, version: nil, country: "Germany", language: nil,
            stars: stars, author: "Reader", date: now.addingTimeInterval(-minute * 60), title: nil, body: "Text",
            translation: nil, reply: nil, state: state
        )
    }

    private static let snapshot = SourceSnapshot(
        apps: [
            AppSummary(id: first, name: "Plumeroot", tint: .lime, listings: [
                StoreListing(store: .appStore, version: "2.1", status: .rejected),
                StoreListing(store: .appStore, version: "2.1", status: .rejected)
            ], isPinned: true),
            AppSummary(id: second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: false)
        ],
        previousVersions: [first: "2.0"],
        reviews: [
            review("r1", app: first, stars: 1, state: .needsReply, minute: 1),
            review("r2", app: first, stars: 5, state: .needsReply, minute: 2),
            review("r3", app: second, stars: 4, state: .replied, minute: 3)
        ]
    )

    private func filled() async -> LiveStore {
        let store = LiveStore()
        await store.replace(Self.asc, with: Self.snapshot)
        return store
    }

    @Test func anEmptyStoreShowsTheNotConnectedOverview() async throws {
        let store = LiveStore()
        let overview = try await store.overview(Self.query)
        #expect(overview.kpis.map(\.title) == ["Net revenue", "Active subscribers", "Downloads", "Average rating"])
        #expect(overview.kpis.map(\.value) == [
            .notConnected(.appStoreConnect), .notConnected(.revenueCat), .notConnected(.appStoreConnect),
            .notConnected(.appStoreConnect)
        ])
        #expect(overview.attention.isEmpty)
        #expect(overview.pulse.isEmpty)
        #expect(overview.firstSync == nil)
        #expect(try await store.apps().isEmpty)
        #expect(try await store.reviews(ReviewQuery(store: .all, view: .all)).isEmpty)
        #expect(try await store.savedReplies().isEmpty)
    }

    @Test func overviewShowsWhatTheSourceGivesAndMarksTheRest() async throws {
        let store = await filled()
        #expect(try await store.apps().map(\.name) == ["Plumeroot", "Nimblefig"])
        let overview = try await store.overview(Self.query)
        #expect(overview.kpis.count == 4)
        #expect(overview.kpis.map(\.value).prefix(3) == [
            .notAvailable(from: .appStoreConnect), .notConnected(.revenueCat), .notAvailable(from: .appStoreConnect)
        ])
        #expect(overview.kpis.last?.value == .waiting("Waiting for ratings"))
        #expect(overview.pulse.map(\.toReply) == [2, 0])
        for row in overview.pulse {
            #expect(row.rating == nil)
            #expect(row.trend.isEmpty)
            #expect(row.netRevenue == .notAvailable(from: .appStoreConnect))
            #expect(row.downloads == .notAvailable(from: .appStoreConnect))
        }
        #expect(overview.waitingReviews.map(\.id.rawValue) == ["r1", "r2"])
    }

    @Test func attentionListsRejectedListingsAndWaitingReviews() async throws {
        let attention = try await filled().overview(Self.query).attention
        // No vendor number in this snapshot: a row says where to add it.
        #expect(attention.map(\.action) == ["Read", "Read", "Add", "Reply"])
        #expect(attention[0].title == "Plumeroot 2.1 was rejected")
        #expect(attention[0].level == .problem)
        #expect(attention[0].target == .product(Self.first))
        // Two platforms with the same version and status still get their own row.
        #expect(Set(attention.map(\.id)).count == 4)
        #expect(attention[2].id == "sales-vendor-number")
        #expect(attention[3].title == "2 reviews need a reply")
        #expect(attention[3].detail == "1 of them is 1 or 2 stars")
        let play = try await filled().overview(MetricQuery(store: .only(.googlePlay), range: .last7Days, now: Self.now))
        #expect(play.attention.isEmpty)
        #expect(play.pulse.isEmpty)
    }

    @Test func productHasVersionsAndNothingInvented() async throws {
        let store = await filled()
        let product = try await store.product(Self.first, Self.query)
        #expect(product.funnel.count == 4)
        #expect(product.funnel.allSatisfy { $0.value == .notAvailable(from: .appStoreConnect) && $0.ofPrevious == nil })
        #expect(product.health.current == "2.1")
        #expect(product.health.previous == "2.0")
        #expect(product.health.rows.count == 4)
        #expect(product.health.rows.first?.current == .waiting("Waiting for ratings"))
        // Adoption comes from Firebase Analytics, which is not connected here.
        #expect(product.health.rows[1].current == .notConnected(.firebaseAnalytics))
        #expect(product.health.rows.dropFirst(2).allSatisfy {
            $0.current == .notAvailable(from: .appStoreConnect) && $0.previous == .notAvailable(from: .appStoreConnect)
        })
        #expect(product.traffic.isEmpty)
        #expect(product.countries.isEmpty)
        #expect(product.reviewsWaiting == 2)
        #expect(Set(product.provenance.keys) == ["funnel", "health", "traffic", "countries", "productReviews"])
        let bare = try await store.product(Self.second, Self.query)
        #expect(bare.health.current == nil)
        #expect(bare.health.previous == nil)
        await #expect(throws: RepositoryError.unknownApp(AppID(rawValue: "nope"))) {
            _ = try await store.product(AppID(rawValue: "nope"), Self.query)
        }
    }

    @Test func theStoreAloneSendsNoReply() async {
        let store = await filled()
        await #expect(throws: ReplyError.readOnly) {
            _ = try await store.sendReply("Thank you", to: ReviewID(rawValue: "r1"))
        }
    }

    @Test func aPinSurvivesTheNextSync() async throws {
        let store = await filled()
        try await store.setPinned([Self.second])
        #expect(try await store.apps().map(\.isPinned) == [false, true])
        var next = Self.snapshot
        next.apps.append(AppSummary(id: AppID(rawValue: "6400000003"), name: "Kiln Timer", tint: .amber,
                                    listings: [], isPinned: true))
        await store.replace(Self.asc, with: next)
        #expect(try await store.apps().map(\.isPinned) == [false, true, true])
    }

    @Test func clearEmptiesEverything() async throws {
        let store = await filled()
        await store.setFirstSync(Self.asc, fraction: 0.5)
        await store.clear(Self.asc)
        #expect(try await store.apps().isEmpty)
        #expect(try await store.needsReplyCount(.all) == 0)
        let overview = try await store.overview(Self.query)
        #expect(overview.kpis.first?.value == .notConnected(.appStoreConnect))
        #expect(overview.firstSync == nil)
        #expect(await store.appIDs(for: Self.asc).isEmpty)
    }

    @Test func aConnectedAccountWithoutAppsIsNotAnError() async throws {
        let store = LiveStore()
        await store.replace(Self.asc, with: SourceSnapshot())
        #expect(try await store.apps().isEmpty)
        let overview = try await store.overview(Self.query)
        #expect(overview.kpis.map(\.value).prefix(3) == [
            .notAvailable(from: .appStoreConnect), .notConnected(.revenueCat), .notAvailable(from: .appStoreConnect)
        ])
        #expect(overview.kpis.last?.value == .waiting("Waiting for ratings"))
        #expect(overview.attention.map(\.id) == ["sales-vendor-number"])
        #expect(try await store.reviews(ReviewQuery(store: .all, view: .all)).isEmpty)
        #expect(try await store.reviewFacets(ReviewQuery(store: .all, view: .all)).total == 0)
    }

    @Test func writesFromAClearedGenerationAreIgnored() async throws {
        let store = LiveStore()
        await store.replace(Self.asc, with: Self.snapshot, generation: 1)
        await store.clear(Self.asc, through: 2)
        await store.replace(Self.asc, with: Self.snapshot, generation: 1)
        await store.setFirstSync(Self.asc, fraction: 0.5, generation: 2)
        #expect(try await store.apps().isEmpty)
        #expect(try await store.overview(Self.query).firstSync == nil)
        await store.replace(Self.asc, with: Self.snapshot, generation: 3)
        #expect(try await store.apps().count == 2)
    }

    @Test func firstSyncProgressShowsOnTheOverview() async throws {
        let store = LiveStore()
        await store.setFirstSync(Self.asc, fraction: 0.4)
        let progress = try #require(try await store.overview(Self.query).firstSync)
        #expect(progress.percent == 40)
        #expect(progress.rows == [FirstSyncRow(
            source: .appStoreConnect,
            fraction: 0.4,
            note: "Apps and reviews · 40%"
        )])
        await store.setFirstSync(Self.asc, fraction: nil)
        #expect(try await store.overview(Self.query).firstSync == nil)
    }
}
