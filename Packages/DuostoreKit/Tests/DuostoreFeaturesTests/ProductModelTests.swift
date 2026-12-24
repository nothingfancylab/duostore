import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)
private let plumeroot = AppID(rawValue: "plumeroot")
private let mapwren = AppID(rawValue: "mapwren")

@MainActor
private func loadedProduct(_ id: AppID, _ scenario: DemoScenario = .sample) async -> (AppModel, ProductModel) {
    let app = AppModel(scenario: scenario, clock: { fixedNow })
    await app.reload()
    let product = ProductModel(app: app, id: id)
    await product.load()
    return (app, product)
}

@MainActor
private func loaded(_ value: Loadable<ProductSnapshot>?) -> ProductSnapshot? {
    guard case let .loaded(snapshot) = value else {
        Issue.record("snapshot is not loaded: \(String(describing: value))")
        return nil
    }
    return snapshot
}

/// Counts `product(_:_:)` calls and records each query's store filter.
private final class CountingProductMetrics: MetricsRepository {
    let inner: any MetricsRepository
    private let stores = Mutex<[StoreFilter]>([])

    init(inner: any MetricsRepository) {
        self.inner = inner
    }

    var calls: [StoreFilter] {
        stores.withLock { $0 }
    }

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        stores.withLock { $0.append(query.store) }
        return try await inner.product(id, query)
    }
}

private struct ProductMetricsFailure: Error {}

/// Fails `product(_:_:)` for one store filter only.
private struct FailingProductMetrics: MetricsRepository {
    let inner: any MetricsRepository
    let failing: StoreFilter

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        if query.store == failing {
            throw ProductMetricsFailure()
        }
        return try await inner.product(id, query)
    }
}

/// Waits at the gate before every `product(_:_:)` call.
private struct GatedProductMetrics: MetricsRepository {
    let inner: any MetricsRepository
    let gate: Gate

    func overview(_ query: MetricQuery) async throws -> OverviewSnapshot {
        try await inner.overview(query)
    }

    func currency() async throws -> CurrencyInfo {
        try await inner.currency()
    }

    func product(_ id: AppID, _ query: MetricQuery) async throws -> ProductSnapshot {
        await gate.wait()
        return try await inner.product(id, query)
    }
}

@MainActor
private func replacingProductMetrics(_ app: AppModel, _ make: (any MetricsRepository) -> any MetricsRepository) {
    let base = app.repositories
    app.repositories = Repositories(
        apps: base.apps, metrics: make(base.metrics), reviews: base.reviews, sources: base.sources, mcp: base.mcp
    )
}

@MainActor
struct ProductModelTests {
    @Test func thePageFilterNeedsAnAppThatIsKnown() {
        let play = StoreFilter.only(.googlePlay)
        #expect(ProductModel.pageFilter(play, stores: nil) == play)
        #expect(ProductModel.pageFilter(play, stores: [.appStore, .googlePlay]) == play)
        #expect(ProductModel.pageFilter(play, stores: [.appStore]) == .all)
        // An App Store app without a version Duostore can show.
        #expect(ProductModel.pageFilter(play, stores: []) == .all)
        #expect(ProductModel.pageFilter(.all, stores: []) == .all)
    }

    /// Its cards have no store control, so a page of "not available" could not be changed from the page.
    @Test func anAppThatIsNotOnTheChosenStoreShowsItsOwn() async throws {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        await app.reload()
        guard case let .loaded(apps) = app.apps else {
            Issue.record("apps are not loaded")
            return
        }
        let single = try #require(apps.first { $0.stores == [.googlePlay] })
        let metrics = CountingProductMetrics(inner: app.repositories.metrics)
        replacingProductMetrics(app) { _ in metrics }
        app.storeFilter = .only(.appStore)
        let product = ProductModel(app: app, id: single.id)
        await product.load()
        // The Reviews card follows the top filter, like All reviews; every other card and the header do not.
        #expect(Set(metrics.calls) == [.all, .only(.appStore)])
        #expect(try #require(loaded(product.cards[.funnel])).funnel.first?.value != .value(0))
        #expect(try #require(loaded(product.snapshot)).funnel.first?.value != .value(0))

        // A choice made on the card itself is kept, and an app on both stores follows the top filter.
        app.setOverride(.all, for: .funnel)
        #expect(product.filter(for: .funnel) == .all)
        app.storeFilter = .all
        app.setOverride(.only(.appStore), for: .funnel)
        #expect(product.filter(for: .funnel) == .only(.appStore))
        app.storeFilter = .only(.appStore)
        let joined = try #require(apps.first { $0.stores.count == 2 })
        #expect(ProductModel(app: app, id: joined.id).filter(for: .traffic) == .only(.appStore))
    }

    @Test func funnelHasFourStepsWithFractionsOfThePrevious() async throws {
        let (_, product) = await loadedProduct(plumeroot)
        let snapshot = try #require(loaded(product.cards[.funnel]))
        #expect(snapshot.funnel.map(\.title) == ["Product page views", "Downloads", "Trial starts", "Paid"])
        #expect(snapshot.funnel.first?.ofPrevious == nil)
        for step in snapshot.funnel.dropFirst() {
            let fraction = try #require(step.ofPrevious)
            #expect((0 ... 1).contains(fraction))
        }
    }

    @Test func zeroPreviousStepGivesNoFraction() async throws {
        // Mapwren is on Google Play only: under App Store its store steps are zero.
        let (app, product) = await loadedProduct(mapwren)
        app.setOverride(.only(.appStore), for: .funnel)
        await product.load()
        let snapshot = try #require(loaded(product.cards[.funnel]))
        #expect(snapshot.funnel[0].value == .value(0))
        #expect(snapshot.funnel[1].ofPrevious == nil)
        #expect(ProductModel.ofPreviousText(snapshot.funnel[1], isFirst: false) == "—")
    }

    @Test func playOnlyAppHasNoAppStoreTraffic() async throws {
        let (_, product) = await loadedProduct(mapwren)
        let traffic = try #require(loaded(product.cards[.traffic])).traffic
        #expect(!traffic.isEmpty)
        #expect(!traffic.contains { $0.source.contains("App Store") || $0.source.contains("Apple") })
        #expect(try !ProductModel.hasSeveralStores(#require(loaded(product.snapshot)).app))
        let other = await loadedProduct(plumeroot).1
        #expect(try ProductModel.hasSeveralStores(#require(loaded(other.snapshot)).app))
    }

    @Test func openReviewsSetsRouteAndPendingApp() async {
        let (app, product) = await loadedProduct(plumeroot)
        product.openReviews()
        #expect(app.route == .reviews)
        #expect(app.pendingReviews == ReviewsHandOff(app: plumeroot, showsWaiting: false))
    }

    @Test func unknownAppFails() async {
        let (_, product) = await loadedProduct(AppID(rawValue: "no-such-app"))
        guard case let .failed(message) = product.snapshot else {
            Issue.record("snapshot should have failed")
            return
        }
        #expect(message == ProductModel.unavailableMessage)
        #expect(product.isUnavailable)
    }

    @Test func everyCardAndTheHeaderLoad() async throws {
        let (_, product) = await loadedProduct(plumeroot)
        let header = try #require(loaded(product.snapshot))
        #expect(header.app.id == plumeroot)
        #expect(header.app.listings.count == 3)
        for card in ProductModel.cards {
            #expect(loaded(product.cards[card])?.app.id == plumeroot)
        }
    }

    @Test func waitingReviewsAreTheNewestThreeForThisApp() async throws {
        let (app, product) = await loadedProduct(plumeroot)
        guard case let .loaded(reviews) = product.waitingReviews else {
            Issue.record("waiting reviews are not loaded")
            return
        }
        #expect(reviews.count <= ProductModel.waitingLimit)
        #expect(!reviews.isEmpty)
        #expect(reviews.allSatisfy { $0.app == plumeroot && $0.state == .needsReply })
        let expected = try await app.repositories.reviews.reviews(
            ReviewQuery(store: .all, view: .needsReply, app: plumeroot, limit: 3)
        )
        #expect(reviews.map(\.id) == expected.map(\.id))
        let waiting = try #require(loaded(product.cards[.productReviews])).reviewsWaiting
        #expect(waiting >= reviews.count)
    }

    @Test func cardOverrideLoadsItsOwnStore() async throws {
        let (app, product) = await loadedProduct(plumeroot)
        app.setOverride(.only(.googlePlay), for: .traffic)
        await product.load()
        let traffic = try #require(loaded(product.cards[.traffic])).traffic
        #expect(traffic.map(\.source) == ["Google Play search", "Google Play explore"])
        let countries = try #require(loaded(product.cards[.countries]))
        #expect(countries.traffic.count == 4)
    }

    @Test func oneProductCallPerDistinctFilter() async {
        let ticks = Mutex(0)
        // A clock that moves on every read: grouping must not depend on equal timestamps.
        let app = AppModel(scenario: .sample, clock: {
            let tick = ticks.withLock { value -> Int in
                value += 1
                return value
            }
            return fixedNow.addingTimeInterval(Double(tick))
        })
        await app.reload()
        let counting = CountingProductMetrics(inner: app.repositories.metrics)
        replacingProductMetrics(app) { _ in counting }
        let product = ProductModel(app: app, id: plumeroot)

        await product.load()
        #expect(counting.calls == [.all])

        app.setOverride(.only(.googlePlay), for: .funnel)
        app.setOverride(.only(.appStore), for: .traffic)
        app.setOverride(.only(.googlePlay), for: .countries)
        await product.load()
        let second = Array(counting.calls.dropFirst())
        #expect(second.count == 3)
        #expect(Set(second) == [.all, .only(.googlePlay), .only(.appStore)])

        // Every card overridden: the header still needs the top filter.
        for card in ProductModel.cards {
            app.setOverride(.only(.googlePlay), for: card)
        }
        await product.load()
        let third = Array(counting.calls.dropFirst(4))
        #expect(third.count == 2)
        #expect(Set(third) == [.all, .only(.googlePlay)])
    }

    @Test func failedFilterOnlyFailsItsCards() async {
        let (app, product) = await loadedProduct(plumeroot)
        app.setOverride(.only(.googlePlay), for: .countries)
        replacingProductMetrics(app) { FailingProductMetrics(inner: $0, failing: .only(.googlePlay)) }
        await product.load()
        #expect(product.cards[.countries] == .failed(ProductModel.failureMessage))
        #expect(!product.isUnavailable)
        guard case .loaded = product.cards[.funnel], case .loaded = product.snapshot else {
            Issue.record("the other cards should still be loaded")
            return
        }
        replacingProductMetrics(app) { _ in Demo.repositories(.sample, now: fixedNow).metrics }
        await product.load()
        guard case .loaded = product.cards[.countries] else {
            Issue.record("countries should load on retry")
            return
        }
    }

    @Test func modelsForDifferentAppsNeverShareData() async throws {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        await app.reload()
        let first = ProductModel(app: app, id: plumeroot)
        await first.load()
        let second = ProductModel(app: app, id: mapwren)
        #expect(second.snapshot == .loading)
        #expect(second.cards.values.allSatisfy { $0 == .loading })
        await second.load()
        #expect(try #require(loaded(second.snapshot)).app.id == mapwren)
        #expect(second.cards.values.allSatisfy { value in
            if case let .loaded(snapshot) = value {
                return snapshot.app.id == mapwren
            }
            return false
        })
    }
}

// MARK: Stale and cancelled loads

@MainActor
extension ProductModelTests {
    @Test func staleLoadIsNotApplied() async throws {
        let (app, product) = await loadedProduct(plumeroot)
        let gate = Gate()
        product.loadWillApply = {
            product.loadWillApply = nil
            await gate.wait()
        }
        // The old load fetched `.all` for traffic; a newer load with a Play override must win.
        let old = Task { await product.load() }
        await gate.untilEntered()
        app.setOverride(.only(.googlePlay), for: .traffic)
        let fresh = Task { await product.load() }
        await fresh.value
        gate.open()
        await old.value
        let traffic = try #require(loaded(product.cards[.traffic])).traffic
        #expect(traffic.map(\.source) == ["Google Play search", "Google Play explore"])
    }

    @Test func cancelledLoadKeepsPreviousState() async {
        let (app, product) = await loadedProduct(plumeroot)
        let before = product.cards[.traffic]
        let reviewsBefore = product.waitingReviews
        app.setOverride(.only(.googlePlay), for: .traffic)
        let gate = Gate()
        replacingProductMetrics(app) { GatedProductMetrics(inner: $0, gate: gate) }
        let task = Task { await product.load() }
        await gate.untilEntered()
        task.cancel()
        gate.open()
        await task.value
        #expect(product.cards[.traffic] == before)
        #expect(product.waitingReviews == reviewsBefore)
        if case .failed = product.snapshot {
            Issue.record("cancellation must not become a failed state")
        }
    }
}
