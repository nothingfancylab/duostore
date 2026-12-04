import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

let reviewsFixedNow = Date(timeIntervalSince1970: 1_780_000_000)

@MainActor
func loadedReviewsModel(_ scenario: DemoScenario) async -> (AppModel, ReviewsModel) {
    let app = AppModel(scenario: scenario, clock: { reviewsFixedNow })
    await app.reload()
    let reviews = ReviewsModel(app: app)
    await reviews.load()
    return (app, reviews)
}

@MainActor
func loadedList(_ model: ReviewsModel) -> [Review] {
    guard case let .loaded(list) = model.reviews else {
        Issue.record("reviews are not loaded: \(model.reviews)")
        return []
    }
    return list
}

/// Counts every call; optionally holds page fetches at a gate or fails them.
final class CountingReviews: ReviewsRepository {
    struct Counts: Equatable {
        var pages = 0
        var facets = 0
        var saved = 0
    }

    let inner: any ReviewsRepository
    let gate: Gate?
    private let state = Mutex(Counts())
    private let failing = Mutex(false)

    init(inner: any ReviewsRepository, gate: Gate? = nil) {
        self.inner = inner
        self.gate = gate
    }

    var counts: Counts {
        state.withLock { $0 }
    }

    func reset() {
        state.withLock { $0 = Counts() }
    }

    func setFailing(_ value: Bool) {
        failing.withLock { $0 = value }
    }

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        state.withLock { $0.pages += 1 }
        if let gate {
            await gate.wait()
        }
        if failing.withLock({ $0 }) {
            throw ReviewsFailure()
        }
        return try await inner.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        state.withLock { $0.facets += 1 }
        return try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        state.withLock { $0.saved += 1 }
        return try await inner.savedReplies()
    }
}

final class CountingApps: AppsRepository {
    let inner: any AppsRepository
    private let calls = Mutex(0)

    init(inner: any AppsRepository) {
        self.inner = inner
    }

    var count: Int {
        calls.withLock { $0 }
    }

    func apps() async throws -> [AppSummary] {
        calls.withLock { $0 += 1 }
        return try await inner.apps()
    }

    func setPinned(_ ids: [AppID]) async throws {
        try await inner.setPinned(ids)
    }
}

struct ReviewsFailure: Error {}

@MainActor
func counting(_ app: AppModel, gate: Gate? = nil) -> (CountingReviews, CountingApps) {
    let repos = app.repositories
    let reviews = CountingReviews(inner: repos.reviews, gate: gate)
    let apps = CountingApps(inner: repos.apps)
    app.repositories = Repositories(
        apps: apps, metrics: repos.metrics, reviews: reviews, sources: repos.sources, mcp: repos.mcp
    )
    return (reviews, apps)
}

/// Serves reviews but fails `reviewFacets`.
struct FacetsFailing: ReviewsRepository {
    let inner: any ReviewsRepository

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        try await inner.reviews(query)
    }

    func reviewFacets(_: ReviewQuery) async throws -> ReviewFacets {
        throw ReviewsFailure()
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try await inner.savedReplies()
    }
}
