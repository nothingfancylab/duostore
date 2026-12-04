import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Reviews": the three newest reviews of this app waiting for a reply, and a link to answer
/// them in All reviews, filtered to this app.
struct ProductReviewsCard: View {
    let product: ProductModel

    private var waiting: Int? {
        guard case let .loaded(snapshot) = product.cards[.productReviews] else { return nil }
        return snapshot.reviewsWaiting
    }

    private var linkTitle: String {
        guard let waiting, waiting > 0 else { return "Open all reviews" }
        return "Reply in all reviews · \(Format.count(Double(waiting))) waiting"
    }

    var body: some View {
        ProductCard(product: product, card: .productReviews, title: "Reviews", skeletonRows: 2) {
            Button(linkTitle) { product.openReviews() }
                .buttonStyle(LinkButtonStyle())
                .lineLimit(1)
                .fixedSize()
                .padding(.trailing, 8)
                .accessibilityIdentifier("product.openReviews")
        } content: { _ in
            switch product.waitingReviews {
            case .loading:
                SkeletonBar(height: 12)
                    .padding(.horizontal, Theme.Space.rowHorizontal)
                    .padding(.vertical, 14)
                    .rowDivider()
            case let .failed(message):
                CardFailure(message: message, card: "Reviews") { Task { await product.load() } }
            case let .loaded(reviews) where reviews.isEmpty || waiting == 0:
                CardNote(text: "No reviews waiting for a reply.")
            case let .loaded(reviews):
                ForEach(reviews.prefix(ProductModel.waitingLimit)) { review in
                    ReviewLine(review: review)
                }
            }
        }
        .accessibilityIdentifier("product.reviews")
    }
}

/// A compact review: stars, store, version and place, date, then the first line of the text.
private struct ReviewLine: View {
    let review: Review

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(WaitingReviewsCard.stars(review.stars))
                    .tracking(1)
                    .foregroundStyle(review.stars <= 2 ? Theme.Color.red : Theme.Color.amber)
                    .accessibilityLabel("\(review.stars) of 5 stars")
                Text(WaitingReviewsCard.meta(review))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 8)
                Text(WaitingReviewsCard.date(review.date))
                    .fixedSize()
            }
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            Text(Self.firstLine(review.body))
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help(review.body)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .combine)
    }

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? text
    }
}
