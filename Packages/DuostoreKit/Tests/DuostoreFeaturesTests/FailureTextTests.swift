import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

/// 2026-12-01T10:00:00Z, the UI tests' frozen clock.
private let failureNow = Date(timeIntervalSince1970: 1_796_119_200)

/// An error whose own description holds what a real one might: a URL with an account id and a body.
private struct LeakyError: Error, CustomStringConvertible {
    var description: String {
        "GET https://example.invalid/v1/accounts/ACCOUNT-1234/reviews -> 500 {\"body\":\"private\"}"
    }
}

private let leakyParts = ["example.invalid", "ACCOUNT-1234", "private", "500"]

private func leaks(_ text: String?) -> Bool {
    guard let text else { return false }
    return leakyParts.contains { text.contains($0) }
}

/// Fails every call while `fails` is set; passes through to `inner` otherwise.
private final class SwitchableReviews: ReviewsRepository {
    let inner: any ReviewsRepository
    let fails = Mutex(true)

    init(inner: any ReviewsRepository) {
        self.inner = inner
    }

    private func check() throws {
        if fails.withLock({ $0 }) {
            throw LeakyError()
        }
    }

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        try check()
        return try await inner.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try check()
        return try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try check()
        return try await inner.savedReplies()
    }
}

private struct FailingApps: AppsRepository {
    func apps() async throws -> [AppSummary] {
        throw LeakyError()
    }

    func setPinned(_: [AppID]) async throws {
        throw LeakyError()
    }
}

private struct LeakyRefreshSources: SourcesRepository {
    let inner: any SourcesRepository

    func sources() async throws -> [SourceStatus] {
        try await inner.sources()
    }

    func summary(now: Date) async throws -> SyncSummary {
        try await inner.summary(now: now)
    }

    func refresh() async throws {
        throw LeakyError()
    }
}

@MainActor
private func sampleApp(_ scenario: DemoScenario = .sample) async -> AppModel {
    let app = AppModel(scenario: scenario, clock: { failureNow })
    await app.reload()
    return app
}

@MainActor
private func replacing(
    _ app: AppModel, apps: (any AppsRepository)? = nil, reviews: (any ReviewsRepository)? = nil,
    sources: (any SourcesRepository)? = nil
) {
    let base = app.repositories
    app.repositories = Repositories(
        apps: apps ?? base.apps, metrics: base.metrics, reviews: reviews ?? base.reviews,
        sources: sources ?? base.sources, mcp: base.mcp
    )
}

@MainActor
struct FailureTextTests {
    @Test func sentencesAreFixedAndNeverTheErrorText() {
        for work in [FailedWork.refresh, .apps, .paletteReviews, .savedReplies, .pins] {
            let sentence = FailureText.sentence(for: LeakyError(), while: work)
            #expect(sentence == FailureText.sentence(for: work))
            #expect(!leaks(sentence))
        }
    }

    @Test func failedAppsLoadShowsTheFixedSentence() async {
        let app = await sampleApp()
        replacing(app, apps: FailingApps())
        await app.reload()
        #expect(app.apps == .failed(FailureText.sentence(for: .apps)))
        #expect(app.pinnedApps.isEmpty)
    }

    @Test func aSourceFailureIsShownAsItsOwnSentenceOnlyForARefresh() {
        let failure = SourceFailure("Can't reach App Store Connect. Check this Mac's internet connection.")
        #expect(FailureText.sentence(for: failure, while: .refresh) == failure.message)
        #expect(FailureText.sentence(for: failure, while: .apps) == FailureText.sentence(for: .apps))
    }

    @Test func failedRefreshShowsTheFixedSentence() async {
        let app = await sampleApp()
        replacing(app, sources: LeakyRefreshSources(inner: app.repositories.sources))
        await app.refresh()
        #expect(app.lastRefreshError == FailureText.sentence(for: .refresh))
        #expect(!leaks(app.lastRefreshError))
    }

    @Test func paletteShowsARetryRowWhenReviewsFail() async throws {
        let app = await sampleApp()
        let reviews = SwitchableReviews(inner: app.repositories.reviews)
        replacing(app, reviews: reviews)
        app.isPalettePresented = true
        let palette = PaletteModel(app: app)
        await palette.load()
        #expect(palette.reviewsFailed)
        let retry = try #require(palette.flatItems.first { $0.id == "review.retry" })
        #expect(retry.title == "Couldn't load reviews")
        #expect(palette.groups.contains { $0.group == .reviews })

        reviews.fails.withLock { $0 = false }
        await palette.activate(retry.id)?.value
        #expect(app.isPalettePresented, "retrying keeps the palette open")
        #expect(!palette.reviewsFailed)
        #expect(!palette.flatItems.contains { $0.id == "review.retry" })
        #expect(palette.flatItems.contains { $0.group == .reviews })
    }

    @Test func savedRepliesFailureIsShownNotHidden() async throws {
        let app = await sampleApp()
        let reviews = SwitchableReviews(inner: app.repositories.reviews)
        let review = try #require(try await app.repositories.reviews.reviews(
            ReviewQuery(store: .all, view: .needsReply, limit: 1)
        ).first)
        let draft = ReplyDraft(review: review, reviews: reviews)
        await draft.loadSavedReplies()
        #expect(draft.savedReplies.isEmpty)
        #expect(draft.savedRepliesFailure == FailureText.sentence(for: .savedReplies))

        reviews.fails.withLock { $0 = false }
        await draft.loadSavedReplies()
        #expect(!draft.savedReplies.isEmpty)
        #expect(draft.savedRepliesFailure == nil)
    }

    @Test func sampleReplyNoteSaysNothingIsSent() async throws {
        let app = await sampleApp()
        let all = try await app.repositories.reviews.reviews(ReviewQuery(store: .all, view: .needsReply))
        let appStore = try #require(all.first { $0.store == .appStore })
        let play = try #require(all.first { $0.store == .googlePlay })
        let sample = ReplyDraft(review: appStore, reviews: app.repositories.reviews, isSampleData: true)
        #expect(sample.note == "One reply per review. Sample data: this reply is not sent to a store.")
        let samplePlay = ReplyDraft(review: play, reviews: app.repositories.reviews, isSampleData: true)
        #expect(samplePlay.note.hasSuffix("Sample data: this reply is not sent to a store."))
        let real = ReplyDraft(review: appStore, reviews: app.repositories.reviews)
        #expect(real.note == "One reply per review. Sending again replaces it. It can take up to 24 hours to show.")
    }

    @Test func reviewsModelDraftsKnowSampleData() async throws {
        let app = await sampleApp()
        let reviews = ReviewsModel(app: app)
        let review = try #require(try await app.repositories.reviews.reviews(
            ReviewQuery(store: .all, view: .needsReply, limit: 1)
        ).first)
        #expect(reviews.draft(for: review).isSampleData)
    }

    @Test func sampleSyncTooltipSaysNothingIsSynced() async {
        let app = await sampleApp()
        #expect(app.syncTooltip.hasPrefix("Sample data: nothing is synced."))
    }

    @Test func paletteFromAllAppsListsEveryApp() async {
        let app = await sampleApp(.stress)
        #expect(app.pinnedApps.count < 30)
        let all = PaletteModel(app: app, listsAllApps: true)
        #expect(all.flatItems.count { $0.group == .apps } == 30)
        let usual = PaletteModel(app: app)
        #expect(usual.flatItems.count { $0.group == .apps } == PaletteModel.maxApps)
        all.query = "a"
        #expect(all.flatItems.count { $0.group == .apps } <= PaletteModel.maxApps)
    }
}
