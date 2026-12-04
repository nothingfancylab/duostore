import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Observation
import Synchronization
import Testing

/// Product detail and the palette open All reviews filtered to an app through `AppModel.pendingReviews`.
@MainActor
struct ReviewsHandOffTests {
    private let plumeroot = AppID(rawValue: "plumeroot")

    private func appAfterOpenReviews() async -> AppModel {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        ProductModel(app: app, id: plumeroot).openReviews()
        return app
    }

    @Test func freshScreenStartsFilteredWithOneLoad() async {
        let app = await appAfterOpenReviews()
        let (counting, _) = counting(app)

        // The screen is created on navigation; its first load already carries the filter.
        let reviews = ReviewsModel(app: app)
        #expect(reviews.loadKey.app == plumeroot)
        await reviews.loadIfNeeded()
        await reviews.loadIfNeeded()

        #expect(counting.counts.pages == 1)
        #expect(reviews.appFilter == plumeroot)
        #expect(app.pendingReviews == nil)
        let list = loadedList(reviews)
        #expect(!list.isEmpty)
        #expect(list.allSatisfy { $0.app == plumeroot })
        // The chip for the app is shown, so it can show as selected.
        #expect(reviews.visibleAppCounts.contains { $0.id == plumeroot })
    }

    @Test func takingThePendingAppDoesNotChangeTheLoadKey() async {
        let app = await appAfterOpenReviews()
        let reviews = ReviewsModel(app: app)
        // The screen's `.task(id: loadKey)` must not restart (and cancel the load) when it is taken.
        let before = reviews.loadKey
        await reviews.loadIfNeeded()
        #expect(reviews.loadKey == before)
        #expect(!reviews.needsLoad)
    }

    @Test func secondModelBuiltInARowStillGetsTheFilter() async {
        // SwiftUI may build the screen's model more than once and keep a later one.
        let app = await appAfterOpenReviews()
        let (counting, _) = counting(app)
        let discarded = ReviewsModel(app: app)
        let kept = ReviewsModel(app: app)
        #expect(app.pendingReviews?.app == plumeroot)
        await kept.loadIfNeeded()
        #expect(kept.appFilter == plumeroot)
        #expect(counting.counts.pages == 1)
        #expect(loadedList(kept).allSatisfy { $0.app == plumeroot })
        #expect(discarded.appFilter == nil)
    }

    @Test func handOffIsUsedOnce() async {
        let app = await appAfterOpenReviews()
        let first = ReviewsModel(app: app)
        await first.loadIfNeeded()
        let later = ReviewsModel(app: app)
        await later.loadIfNeeded()
        #expect(later.appFilter == nil)
    }

    @Test func handOffWhileTheScreenIsAliveFiltersWithOneLoadAndKeepsDrafts() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.route = .reviews
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()
        #expect(reviews.appFilter == nil)
        guard let target = loadedList(reviews).first(where: { $0.app == plumeroot }),
              let other = loadedList(reviews).first(where: { $0.app != plumeroot })
        else {
            Issue.record("sample has no Plumeroot review and another app's review")
            return
        }
        // Unsent drafts, one of them in an open composer.
        reviews.draft(for: target).text = "Thanks for the report"
        reviews.draft(for: other).text = "Draft for another app"
        reviews.composing = other.id
        let (counting, _) = counting(app)
        let keyBefore = reviews.loadKey

        // The screen watches the hand-off counter and takes the hand-off when it changes.
        let changed = Mutex(false)
        withObservationTracking {
            _ = app.reviewsHandOff
        } onChange: {
            changed.withLock { $0 = true }
        }

        // The palette opens a review while All reviews is already showing.
        app.openReviews(for: plumeroot)
        #expect(changed.withLock { $0 })
        reviews.takeHandOff()
        #expect(reviews.loadKey != keyBefore)
        #expect(reviews.needsLoad)
        await reviews.loadIfNeeded()
        await reviews.loadIfNeeded()

        #expect(counting.counts.pages == 1)
        #expect(reviews.appFilter == plumeroot)
        #expect(app.pendingReviews == nil)
        #expect(loadedList(reviews).allSatisfy { $0.app == plumeroot })
        // The same model: drafts keep their text, and the filtered-out one stays stored.
        #expect(reviews.draft(for: target).text == "Thanks for the report")
        #expect(reviews.draft(for: other).text == "Draft for another app")
        #expect(reviews.composing == other.id)
    }

    @Test func handOffToTheAppAlreadyShownDoesNotReload() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.route = .reviews
        let reviews = ReviewsModel(app: app)
        reviews.appFilter = plumeroot
        await reviews.loadIfNeeded()
        let (counting, _) = counting(app)
        let keyBefore = reviews.loadKey

        // Product detail of the app already shown (same view, no language reset).
        app.openReviews(for: plumeroot)
        #expect(reviews.loadKey == keyBefore)
        reviews.takeHandOff()
        #expect(reviews.loadKey == keyBefore)
        #expect(!reviews.needsLoad)
        await reviews.loadIfNeeded()
        #expect(counting.counts.pages == 0)
        #expect(app.pendingReviews == nil)
    }

    @Test func paletteHandOffShowsTheWaitingViewWithNoLanguage() async throws {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.route = .reviews
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()
        let language = try #require(reviews.languages.first)
        reviews.view = .all
        reviews.language = language
        await reviews.loadIfNeeded()

        app.openReviews(for: plumeroot, showingWaiting: true)
        reviews.takeHandOff()
        #expect(reviews.view == .needsReply)
        #expect(reviews.language == nil)
        #expect(reviews.appFilter == plumeroot)
        await reviews.loadIfNeeded()
        let list = loadedList(reviews)
        #expect(!list.isEmpty)
        #expect(list.allSatisfy { $0.app == plumeroot && $0.reply == nil })
    }

    @Test func freshScreenTakesTheWaitingViewInItsFirstKey() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.openReviews(for: plumeroot, showingWaiting: true)
        let reviews = ReviewsModel(app: app)
        let before = reviews.loadKey
        #expect(before.view == .needsReply)
        #expect(before.language == nil)
        await reviews.loadIfNeeded()
        #expect(reviews.loadKey == before)
    }

    @Test func handOffDuringALoadEndsWithTheHandedOffFilter() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.route = .reviews
        let gate = Gate()
        let (counting, _) = counting(app, gate: gate)
        let reviews = ReviewsModel(app: app)

        // The first, unfiltered load is held at the gate.
        let first = Task { await reviews.loadIfNeeded() }
        await gate.untilEntered()

        // The hand-off arrives; the screen takes it and its task starts a load for the new key.
        app.openReviews(for: plumeroot)
        reviews.takeHandOff()
        #expect(reviews.needsLoad)
        let second = Task { await reviews.loadIfNeeded() }
        // Bounded, so a regression fails here instead of hanging the job.
        var yields = 0
        while counting.counts.pages < 2, yields < 10000 {
            await Task.yield()
            yields += 1
        }
        #expect(counting.counts.pages >= 2)
        gate.open()
        await first.value
        await second.value

        #expect(reviews.appFilter == plumeroot)
        #expect(!reviews.needsLoad)
        let list = loadedList(reviews)
        #expect(!list.isEmpty)
        // Nothing from the unfiltered load was applied.
        #expect(list.allSatisfy { $0.app == plumeroot })
    }

    @Test func scenarioChangeDropsThePendingApp() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        app.pendingReviews = ReviewsHandOff(app: plumeroot, showsWaiting: false)
        await app.use(.sample).value
        #expect(app.pendingReviews == nil)
    }
}
