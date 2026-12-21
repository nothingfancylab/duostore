import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The average App Store rating on the overview tile, the pulse and the product's release health.
struct LiveStoreRatingsTests {
    private static let now = Date(timeIntervalSince1970: 1_796_205_600) // 2026-12-02T10:00:00Z
    private static let first = AppID(rawValue: "6400000001")
    private static let second = AppID(rawValue: "6400000002")
    private static let third = AppID(rawValue: "6400000003")

    private static let ratings = StoreRatings(storefronts: ["US", "TR"], apps: [
        first: AppRating(average: 4.0, count: 100, storefronts: ["US"]),
        second: AppRating(average: 5.0, count: 300, storefronts: ["US", "TR"])
    ])

    private func store(_ ratings: StoreRatings?) async -> LiveStore {
        let store = LiveStore()
        await store.replace(.appStoreConnect, with: SourceSnapshot(
            apps: [
                AppSummary(id: Self.first, name: "Plumeroot", tint: .lime, listings: [], isPinned: true),
                AppSummary(id: Self.second, name: "Nimblefig", tint: .cyan, listings: [], isPinned: true),
                AppSummary(id: Self.third, name: "Quietfern", tint: .violet, listings: [], isPinned: false)
            ],
            salesState: .noVendorNumber
        ))
        if let ratings {
            await store.setRatings(ratings)
        }
        return store
    }

    private func query(_ filter: StoreFilter = .all) -> MetricQuery {
        MetricQuery(store: filter, range: .last7Days, now: Self.now)
    }

    private func tile(_ store: LiveStore, _ filter: StoreFilter = .all) async throws -> KPI {
        try #require(try await store.overview(query(filter)).kpis.first { $0.title == "Average rating" })
    }

    @Test func theTileIsTheMeanOfTheAppsWeightedByCount() async throws {
        let kpi = try await tile(store(Self.ratings))
        // (4.0 × 100 + 5.0 × 300) / 400 = 4.75.
        #expect(kpi.value == .value(Format.rating(4.75) + " ★"))
        #expect(kpi.delta == nil)
        #expect(kpi.spark.isEmpty)
        #expect(kpi.sub == "400 ratings in 2 storefronts")
        #expect(kpi.provenance.rows == [
            ProvenanceRow(label: "Source", text: "App Store public lookup"),
            ProvenanceRow(label: "Storefronts", text: "US, TR"),
            ProvenanceRow(label: "Counts", text: "All versions")
        ])
    }

    @Test func oneRatingInOneStorefrontIsSingular() async throws {
        let kpi = try await tile(store(StoreRatings(storefronts: ["US"], apps: [
            Self.first: AppRating(average: 3.0, count: 1, storefronts: ["US"])
        ])))
        #expect(kpi.value == .value("3.0 ★"))
        #expect(kpi.sub == "1 rating in 1 storefront")
    }

    @Test func thePulseShowsEachAppsRatingAndNilWithoutOne() async throws {
        let pulse = try await store(Self.ratings).overview(query()).pulse
        #expect(pulse.map(\.rating) == [4.0, 5.0, nil])
    }

    @Test func beforeTheFirstFetchTheTileAndTheHealthRowWait() async throws {
        let store = await store(nil)
        let kpi = try await tile(store)
        #expect(kpi.value == .waiting("Waiting for ratings"))
        #expect(kpi.sub == "Waiting for ratings")
        #expect(try await store.overview(query()).pulse.allSatisfy { $0.rating == nil })
        let row = try #require(try await store.product(Self.first, query()).health.rows.first)
        #expect(row == HealthRow(title: "Average rating", current: .waiting("Waiting for ratings"),
                                 previous: .notAvailable(from: .appStoreConnect)))
    }

    @Test func withoutAnyRatingTheTileSaysSo() async throws {
        let kpi = try await tile(store(StoreRatings(storefronts: ["US"], apps: [:])))
        #expect(kpi.value == .value("—"))
        #expect(kpi.sub == "No ratings yet")
        #expect(kpi.delta == nil)
        // Nothing is counted, so the tile covers nothing.
        #expect(kpi.covers == Coverage.none)
    }

    @Test func theHealthRowHasTheCurrentRatingOnly() async throws {
        let store = await store(Self.ratings)
        let product = try await store.product(Self.second, query())
        #expect(product.health.rows.map(\.title) == ["Average rating", "Adoption"])
        #expect(product.health.rows.first == HealthRow(
            title: "Average rating", current: .value("5.0"), previous: .notAvailable(from: .appStoreConnect)
        ))
        #expect(product.provenance["health"]?.rows.contains(ProvenanceRow(
            label: "Rating", text: "App Store public lookup, all versions; storefronts US, TR"
        )) == true)
        let unrated = try await store.product(Self.third, query())
        #expect(unrated.health.rows.first?.current == .value("—"))
    }

    @Test func withoutTheAppStoreInTheFilterTheTileIsNotGiven() async throws {
        let kpi = try await tile(store(Self.ratings), .only(.googlePlay))
        #expect(kpi.value == .notAvailable(from: .appStoreConnect))
    }

    @Test func clearingTheSourceForgetsTheRatings() async {
        let store = await store(Self.ratings)
        await store.clear(.appStoreConnect, through: 3)
        #expect(await store.ratings == nil)
        await store.setRatings(Self.ratings, generation: 3)
        #expect(await store.ratings == nil)
        await store.setRatings(Self.ratings, generation: 4)
        #expect(await store.ratings == Self.ratings)
    }
}
