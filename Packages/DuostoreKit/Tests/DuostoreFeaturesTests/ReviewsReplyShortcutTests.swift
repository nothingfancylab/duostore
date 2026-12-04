import DuostoreCore
@testable import DuostoreFeatures
import Foundation
import Testing

/// `R` on All reviews opens the composer on the first review in the list.
@MainActor
struct ReviewsReplyShortcutTests {
    @Test func composesTheFirstReviewInTheList() async throws {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()
        let first = try #require(loadedList(reviews).first)

        #expect(reviews.composeFirstReview())
        #expect(reviews.composing == first.id)
        #expect(reviews.draft(for: first).review.id == first.id)
    }

    @Test func keepsATypedDraft() async throws {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()
        let first = try #require(loadedList(reviews).first)
        reviews.draft(for: first).text = "Thanks"
        reviews.composing = nil

        #expect(reviews.composeFirstReview())
        #expect(reviews.draft(for: first).text == "Thanks")
    }

    @Test func doesNothingWithoutReviews() async {
        let app = AppModel(scenario: .empty, clock: { reviewsFixedNow })
        await app.reload()
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()

        #expect(!reviews.composeFirstReview())
        #expect(reviews.composing == nil)
    }
}
