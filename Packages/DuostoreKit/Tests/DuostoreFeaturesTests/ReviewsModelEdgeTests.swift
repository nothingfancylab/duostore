import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

/// Holds the task the screen's `.task(id:)` is running, so a test can cancel it like SwiftUI does.
@MainActor
private final class ScreenTask {
    var task: Task<Void, Never>?
}

/// Serves a fixed list of reviews with the repository contract's filtering and paging.
private struct FixedReviews: ReviewsRepository {
    let list: [Review]

    private func matching(_ query: ReviewQuery) -> [Review] {
        list.filter { review in
            query.store.includes(review.store)
                && (query.app == nil || review.app == query.app)
                && query.matchesLanguage(review.language)
        }
    }

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        let all = matching(query)
        let start = min(query.offset, all.count)
        let end = query.limit.map { min(start + $0, all.count) } ?? all.count
        return Array(all[start ..< end])
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        let all = matching(query)
        var byApp: [AppID: Int] = [:]
        var anyApp = query
        anyApp.app = nil
        for review in matching(anyApp) {
            byApp[review.app, default: 0] += 1
        }
        let views = Dictionary(uniqueKeysWithValues: ReviewView.allCases.map { ($0, all.count) })
        return ReviewFacets(
            byView: views, byApp: byApp, languages: Set(list.compactMap(\.language)).sorted(), total: all.count,
            needsReply: list.count
        )
    }

    func needsReplyCount(_: StoreFilter) async throws -> Int {
        list.count
    }

    func sendReply(_: String, to _: ReviewID) async throws -> Review {
        throw ReplyError.unknownReview
    }

    func savedReplies() async throws -> [SavedReply] {
        []
    }
}

private func review(_ id: String, language: String) -> Review {
    Review(
        id: ReviewID(rawValue: id), app: AppID(rawValue: "plumeroot"), store: .appStore, version: "1.0",
        country: "Germany", language: language, stars: 4, author: "quiet_otter", date: reviewsFixedNow,
        title: nil, body: "Gut.", translation: "Good.", reply: nil, state: .needsReply
    )
}

@MainActor
struct ReviewsModelEdgeTests {
    /// The screen cancels its running task as soon as the key changes. Clearing a stale filter changes
    /// the key, so the corrective load must not depend on the cancelled task.
    @Test func clearedFilterSurvivesTheScreenCancellingItsTask() async {
        let (app, model) = await loadedReviewsModel(.sample)
        // Mapwren is only on Google Play.
        model.appFilter = AppID(rawValue: "mapwren")
        await model.loadIfNeeded()
        app.storeFilter = .only(.appStore)

        let screen = ScreenTask()
        model.loadWillApply = {
            if model.appFilter == nil {
                screen.task?.cancel()
            }
        }
        screen.task = Task { await model.loadIfNeeded() }
        await screen.task?.value
        // The key changed (the app filter was cleared): SwiftUI cancels and starts a new task.
        screen.task?.cancel()
        model.loadWillApply = nil
        await model.loadIfNeeded()

        #expect(model.appFilter == nil)
        let list = loadedList(model)
        #expect(list.count == 5)
        #expect(list.allSatisfy { $0.store == .appStore })
        #expect(model.appCounts.allSatisfy { summary in summary.app.listings.contains { $0.store == .appStore } })
    }

    @Test func aLanguageMatchesEveryValueWithTheSameName() async {
        let (app, model) = await loadedReviewsModel(.sample)
        let repos = app.repositories
        app.repositories = Repositories(
            apps: repos.apps, metrics: repos.metrics,
            reviews: FixedReviews(list: [
                review("a", language: "de"), review("b", language: "German"), review("c", language: "Turkish")
            ]),
            sources: repos.sources, mcp: repos.mcp
        )
        await app.reload()
        await model.loadIfNeeded()
        #expect(model.languages.map(ReviewsModel.languageName) == ["German", "Turkish"])
        model.language = model.languages.first
        await model.loadIfNeeded()
        #expect(Set(loadedList(model).map(\.id.rawValue)) == ["a", "b"])
    }

    @Test func loadMoreWaitsForARunningLoad() async {
        let (app, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.loadIfNeeded()
        let gate = Gate()
        let (reviews, _) = counting(app, gate: gate)
        model.view = .needsReply
        let load = Task { await model.loadIfNeeded() }
        await gate.untilEntered()
        let more = Task { await model.loadMore() }
        #expect(!model.isLoadingMore)
        gate.open()
        await more.value
        await load.value
        #expect(reviews.counts.pages == 1)
        #expect(loadedList(model).count == ReviewsModel.pageSize)
        #expect(loadedList(model).allSatisfy { $0.state == .needsReply })
    }

    @Test func aFailedPageKeepsTheListAndOffersARetry() async {
        let (app, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.loadIfNeeded()
        let (reviews, _) = counting(app)
        reviews.setFailing(true)
        await model.loadMore()
        #expect(model.loadMoreFailed)
        #expect(loadedList(model).count == ReviewsModel.pageSize)
        #expect(model.hasMore)
        reviews.setFailing(false)
        await model.loadMore()
        #expect(!model.loadMoreFailed)
        #expect(loadedList(model).count == 2 * ReviewsModel.pageSize)
    }

    @Test func aNewLoadClearsAFailedPage() async {
        let (app, model) = await loadedReviewsModel(.stress)
        model.view = .all
        await model.loadIfNeeded()
        let (reviews, _) = counting(app)
        reviews.setFailing(true)
        await model.loadMore()
        reviews.setFailing(false)
        model.view = .needsReply
        await model.loadIfNeeded()
        #expect(!model.loadMoreFailed)
    }

    @Test func failedFacetsClearTheLanguages() async {
        let (app, model) = await loadedReviewsModel(.sample)
        #expect(!model.languages.isEmpty)
        let repos = app.repositories
        app.repositories = Repositories(
            apps: repos.apps, metrics: repos.metrics, reviews: FacetsFailing(inner: repos.reviews),
            sources: repos.sources, mcp: repos.mcp
        )
        await model.load()
        #expect(model.languages.isEmpty)
    }
}
