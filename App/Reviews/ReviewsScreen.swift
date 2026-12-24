import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// All reviews: header, view and app chips, the language filter, saved replies and the review list.
/// Nothing connected shows `EmptyReviews`. The top-bar store filter applies; the range does not.
struct ReviewsScreen: View {
    @State private var reviews: ReviewsModel

    init(model: AppModel) {
        _reviews = State(initialValue: ReviewsModel(app: model))
    }

    private var app: AppModel {
        reviews.app
    }

    static let provenance = Provenance(rows: [
        ProvenanceRow(label: "Source", text: "App Store Connect customer reviews, Google Play reviews"),
        ProvenanceRow(label: "Translation", text: "Shown by the store where it gives one"),
        ProvenanceRow(
            label: "Note",
            text: "Google Play only returns reviews from the last 7 days. Duostore keeps them from the first sync on."
        )
    ])

    var body: some View {
        ScrollViewReader { proxy in
            content
                // `R`: the composer opens on the first review, scrolled into view only when it is not.
                .onChange(of: app.replyRequests) {
                    if reviews.composeFirstReview(), let id = reviews.composing {
                        withAnimation(nil) { proxy.scrollTo(id) }
                    }
                }
        }
        // No label here: the review stack inside is named "Reviews".
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.reviews")
    }

    private var content: some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 16) {
                header
                if reviews.hasLoaded {
                    if reviews.isConnected {
                        ReviewViewChips(model: reviews)
                        ReviewAppChips(model: reviews)
                        list
                    } else {
                        EmptyReviews(app: app)
                            .padding(.top, 8)
                    }
                }
            }
            .padding(Theme.Space.page)
            .frame(maxWidth: 1000, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            // The lazy stack is an element of its own in the accessibility tree (a list): it needs a
            // name, and the name must not repeat its role ("Review list" reads "list" twice).
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Reviews")
        }
        .scrollIndicators(.automatic)
        .background(Theme.Color.window)
        // One reload per change; `loadIfNeeded` skips a key whose load (for example after a send) has started.
        .task(id: reviews.loadKey) {
            await reviews.loadIfNeeded()
        }
        // A hand-off (palette, Product detail) while this screen shows: same model, drafts kept.
        .onChange(of: app.reviewsHandOff) {
            reviews.takeHandOff()
        }
        .onChange(of: reviews.failureCount) {
            AccessibilityNotification.Announcement(ReviewsModel.failureMessage).post()
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 16) {
            Text("All reviews")
                .font(Theme.Font.pageTitle)
                .tracking(-0.24)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if reviews.hasLoaded, reviews.isConnected {
                Text(reviews.subtitle)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textMuted)
                    .lineLimit(1)
                    .accessibilityIdentifier("reviews.subtitle")
                DataSourceButton(Self.provenance)
            }
        }
    }

    @ViewBuilder private var list: some View {
        switch reviews.reviews {
        case .loading:
            ForEach(0 ..< 3, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 10) {
                    SkeletonBar(width: 240, height: 10)
                    SkeletonBar(height: 12)
                    SkeletonBar(width: 320, height: 12)
                }
                .padding(Theme.Space.cardInsets)
                .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            }
        case let .failed(message):
            ReviewsLoadFailure(message: message) { Task { await reviews.load() } }
        case let .loaded(list) where list.isEmpty:
            EmptyReviewView(message: reviews.emptyMessage)
        case let .loaded(list):
            ForEach(Array(list.enumerated()), id: \.element.id) { index, review in
                ReviewCard(model: reviews, review: review, index: index)
            }
            if reviews.hasMore {
                ShowMoreRow(model: reviews, shown: list.count)
            }
        }
    }
}

/// "Showing 50 of 1,042" and "Show 50 more" at the end of a list with more pages.
/// New cards are appended below, so the scroll position stays where it is.
private struct ShowMoreRow: View {
    let model: ReviewsModel
    let shown: Int

    var body: some View {
        HStack(spacing: 12) {
            Text("Showing \(Format.count(Double(shown))) of \(Format.count(Double(model.total)))")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
                .accessibilityIdentifier("reviews.showing")
            Spacer(minLength: 8)
            if model.isLoadingMore {
                ProgressView().controlSize(.small)
            }
            if model.loadMoreFailed, !model.isLoadingMore {
                Text("Could not load more reviews.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .accessibilityIdentifier("reviews.moreError")
                Button("Try again") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(.duostore(.secondary))
                .accessibilityIdentifier("reviews.moreRetry")
            } else {
                Button("Show \(min(ReviewsModel.pageSize, model.total - shown)) more") {
                    Task { await model.loadMore() }
                }
                .buttonStyle(.duostore(.secondary))
                .disabled(model.isLoadingMore)
                .accessibilityIdentifier("reviews.showMore")
            }
        }
        .padding(.vertical, 4)
    }
}

#if DEBUG
    #Preview("Right-to-left text") {
        VStack(alignment: .leading, spacing: 12) {
            DirectionalText("التطبيق رائع لكن المزامنة بطيئة أحياناً.")
            DirectionalText("The app is great, but syncing is sometimes slow.")
            DirectionalText("האפליקציה מצוינת אבל הסנכרון איטי לפעמים.")
        }
        .font(Theme.Font.reviewBody)
        .foregroundStyle(Theme.Color.textPrimary)
        .padding(24)
        .frame(width: 500)
        .background(Theme.Color.card)
    }
#endif
