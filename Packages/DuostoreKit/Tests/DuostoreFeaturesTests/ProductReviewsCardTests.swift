import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

/// The Product Reviews card follows the top store filter, so its "N waiting" matches the
/// All reviews screen it opens (which also follows the top filter).
@MainActor
struct ProductReviewsCardTests {
    private let plumeroot = AppID(rawValue: "plumeroot")

    @Test func reviewsCardIgnoresACardOverrideAndMatchesAllReviews() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        app.storeFilter = .only(.appStore)
        // A leftover override must not split the card from the screen it opens.
        app.setOverride(.only(.googlePlay), for: .productReviews)
        let product = ProductModel(app: app, id: plumeroot)
        await product.load()

        guard case let .loaded(snapshot) = product.cards[.productReviews],
              case let .loaded(rows) = product.waitingReviews
        else {
            Issue.record("the reviews card is not loaded")
            return
        }
        #expect(rows.allSatisfy { $0.store == .appStore })
        #expect(ProductModel.reviewsFilter(app) == .only(.appStore))

        product.openReviews()
        let reviews = ReviewsModel(app: app)
        await reviews.loadIfNeeded()
        #expect(reviews.appFilter == plumeroot)
        #expect(reviews.counts[.needsReply] == snapshot.reviewsWaiting)
        #expect(reviews.total == snapshot.reviewsWaiting)
    }
}
