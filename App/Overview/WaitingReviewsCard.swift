import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Reviews waiting for a reply": up to three reviews, each with an inline reply composer.
/// One composer is open at a time; a sent reply takes the review off the list.
struct WaitingReviewsCard: View {
    let overview: OverviewModel

    @State private var draft: ReplyDraft?

    private var app: AppModel {
        overview.app
    }

    var body: some View {
        Card(padded: false) {
            CardHeader(title: "Reviews waiting for a reply", overrideText: app.overridePill(for: .waitingReviews)) {
                Button("Open all reviews") { app.route = .reviews }
                    .buttonStyle(LinkButtonStyle())
                    .fixedSize()
                    .padding(.trailing, 8)
                    .accessibilityIdentifier("overview.waiting.openAll")
                CardStorePicker(app: app, card: .waitingReviews)
                DataSourceButton(OverviewProvenance.reviews)
            }
            content
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reviews waiting for a reply")
    }

    @ViewBuilder private var content: some View {
        switch overview.waiting {
        case .loading:
            ForEach(0 ..< 2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBar(width: 200, height: 10)
                    SkeletonBar(height: 12)
                }
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.vertical, Theme.Space.rowVerticalLoose)
                .rowDivider()
            }
        case let .failed(message):
            CardFailure(message: message, card: "Reviews waiting for a reply") { Task { await overview.load() } }
        case let .loaded(reviews) where reviews.isEmpty:
            CardNote(text: "No reviews are waiting for a reply.")
        case let .loaded(reviews):
            ForEach(Array(reviews.prefix(3).enumerated()), id: \.element.id) { index, review in
                row(review, index: index)
            }
        }
    }

    private func row(_ review: Review, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            metaLine(review)

            Text(review.body)
                .font(Theme.Font.body)
                .lineSpacing(Theme.Font.bodyLineSpacing)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let translation = review.translation {
                Text("Translated by the store: \(translation)")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let draft, draft.review.id == review.id {
                ReplyComposer(draft: draft, onCancel: { self.draft = nil }, onSent: { sent in
                    self.draft = nil
                    Task { await overview.didSend(sent) }
                })
            } else {
                Button("Reply") {
                    draft = ReplyDraft(
                        review: review,
                        reviews: app.repositories.reviews,
                        isSampleData: app.isSampleData
                    )
                }
                .buttonStyle(.duostore(.secondary))
                .accessibilityLabel("Reply to \(review.author)")
                .accessibilityIdentifier("overview.waiting.reply.\(index)")
            }
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Review by \(review.author)")
    }

    private func metaLine(_ review: Review) -> some View {
        HStack(spacing: 10) {
            Text(Self.stars(review.stars))
                .tracking(1)
                .foregroundStyle(review.stars <= 2 ? Theme.Color.red : Theme.Color.amber)
                .accessibilityLabel("\(review.stars) of 5 stars")
            Text(app.appName(for: review.app) ?? review.app.rawValue)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
            Text(Self.meta(review))
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(Self.date(review.date))
                .fixedSize()
        }
        .font(Theme.Font.sub)
        .foregroundStyle(Theme.Color.textMuted)
    }

    /// "★★☆☆☆" for 2 stars.
    static func stars(_ count: Int) -> String {
        let filled = min(max(count, 0), 5)
        return String(repeating: "★", count: filled) + String(repeating: "☆", count: 5 - filled)
    }

    /// "Google Play · 2.4 · Turkish"; English reviews, and reviews without a language, show the
    /// country instead. A missing version or country (Google Play gives none) is left out.
    static func meta(_ review: Review) -> String {
        let place = review.language.flatMap { $0 == "English" ? nil : $0 } ?? review.country
        return [review.store.displayName, review.version, place].compactMap(\.self).filter { !$0.isEmpty }
            .joined(separator: " · ")
    }

    /// Read once: the clock (frozen in UI tests) and the zone (the Mac's, or GMT with a frozen clock).
    private static let options = LaunchOptions.current

    /// "Nov 28", or "Nov 28, 2025" when the year is not the app clock's current year.
    static func date(_ date: Date) -> String {
        Format.shortDate(date, now: options.clock(), timeZone: options.displayTimeZone)
    }
}
