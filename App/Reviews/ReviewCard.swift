import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// One review on the All reviews screen: app, store · version · country, stars, state and date;
/// the title and text (selectable, in the string's own writing direction); the translation toggle;
/// the current reply; and "Reply" / "Edit reply", which opens the inline composer (not on the
/// person's own data: nothing is written to a store in this version).
struct ReviewCard: View {
    let model: ReviewsModel
    let review: Review
    let index: Int

    private var app: AppModel {
        model.app
    }

    private var summary: AppSummary? {
        model.appCounts.first { $0.app.id == review.app }?.app ?? app.summary(for: review.app)
    }

    /// True when the text is longer than the collapsed 8 lines.
    @State private var isTruncated = false

    private var isExpanded: Bool {
        model.expanded.contains(review.id)
    }

    private var isComposing: Bool {
        model.composing == review.id
    }

    private var showsTranslation: Bool {
        review.translation != nil && model.showingTranslation.contains(review.id)
    }

    /// Low-star reviews still waiting for a reply get a red border.
    private var isUrgent: Bool {
        review.stars <= 2 && review.state == .needsReply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            metaLine
            if let title = review.title, !title.isEmpty {
                DirectionalText(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            CollapsibleText(
                text: showsTranslation ? review.translation ?? review.body : review.body,
                isExpanded: isExpanded,
                isTruncated: $isTruncated
            )
            .font(Theme.Font.reviewBody)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textPrimary)
            if isTruncated || isExpanded || review.translation != nil {
                HStack(spacing: 16) {
                    if isTruncated || isExpanded {
                        Button(isExpanded ? "Show less" : "Show more") {
                            model.toggleExpanded(review.id)
                        }
                        .buttonStyle(UnderlineButtonStyle())
                        .accessibilityIdentifier("reviews.card.\(index).more")
                    }
                    if review.translation != nil {
                        Button(showsTranslation ? "Show original" : "Show translation") {
                            model.toggleTranslation(review.id)
                        }
                        .buttonStyle(UnderlineButtonStyle())
                        .accessibilityIdentifier("reviews.card.\(index).translation")
                    }
                }
            }
            if let reply = review.reply {
                replyBox(reply)
            }
            if isComposing {
                ReplyComposer(
                    draft: model.draft(for: review),
                    onCancel: { model.composing = nil },
                    onSent: { sent in Task { await model.didSend(sent) } }
                )
            } else if review.reply == nil || app.canEditReplies {
                Button(review.reply == nil ? "Reply" : "Edit reply") {
                    _ = model.draft(for: review)
                    model.composing = review.id
                }
                .buttonStyle(.duostore(.secondary))
                .accessibilityLabel(review
                    .reply == nil ? "Reply to \(review.author)" : "Edit reply to \(review.author)")
                .accessibilityIdentifier("reviews.card.\(index).reply")
            }
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card)
                .strokeBorder(isUrgent ? Theme.Color.redBorder : Theme.Color.border, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Review by \(review.author)")
        .accessibilityIdentifier("reviews.card.\(index)")
    }

    private var metaLine: some View {
        HStack(spacing: 10) {
            if let summary {
                AppBadge(app: summary)
                    .accessibilityHidden(true)
            }
            Text(summary?.name ?? review.app.rawValue)
                .fontWeight(.semibold)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: 220, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
            Text(Self.meta(review))
                .lineLimit(1)
            StarRating(stars: review.stars)
                .fixedSize()
            Spacer(minLength: 8)
            HStack(spacing: 8) {
                Text(review.state == .needsReply ? "Needs reply" : "Replied")
                    .fontWeight(.semibold)
                    .foregroundStyle(review.state == .needsReply ? Theme.Color.amber : Theme.Color.green)
                Text(WaitingReviewsCard.date(review.date))
            }
            .fixedSize()
        }
        .font(Theme.Font.sub)
        .foregroundStyle(Theme.Color.textMuted)
    }

    private func replyBox(_ reply: ReviewReply) -> some View {
        let header = Text("\(reply.senderText) · \(WaitingReviewsCard.date(reply.date)) · ")
            .foregroundStyle(Theme.Color.textMuted)
        let body = Text(reply.text).foregroundStyle(Theme.Color.textSecondary)
        return Text("\(header)\(body)")
            .font(Theme.Font.sub)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.Color.sidebar, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .accessibilityIdentifier("reviews.card.\(index).currentReply")
    }

    /// "App Store · 2.4 · United States", skipping missing parts.
    static func meta(_ review: Review) -> String {
        [review.store.displayName, review.version, review.country]
            .compactMap(\.self)
            .filter { !$0.isEmpty }
            .joined(separator: " · ")
    }
}

/// Five star shapes, filled up to the rating: red for 1 and 2 stars, amber otherwise.
/// Read as "N of 5 stars".
struct StarRating: View {
    let stars: Int

    var body: some View {
        let filled = min(max(stars, 0), 5)
        HStack(spacing: 1) {
            ForEach(0 ..< 5, id: \.self) { position in
                Image(systemName: position < filled ? "star.fill" : "star")
                    .font(.system(size: 10, weight: .semibold))
            }
        }
        .foregroundStyle(filled <= 2 ? Theme.Color.red : Theme.Color.amber)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(filled) of 5 stars")
        .accessibilityAddTraits(.isImage)
    }
}

/// Selectable text laid out in its own writing direction, so right-to-left reviews align right
/// even in a left-to-right window.
struct DirectionalText: View {
    let text: String
    var lineLimit: Int?

    init(_ text: String, lineLimit: Int? = nil) {
        self.text = text
        self.lineLimit = lineLimit
    }

    var body: some View {
        Text(text)
            .lineLimit(lineLimit)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .environment(\.layoutDirection, TextDirection.of(text) == .rightToLeft ? .rightToLeft : .leftToRight)
    }
}

/// Review text collapsed to `collapsedLines` unless expanded. Two hidden copies measure whether
/// the full text is longer, and report it through `isTruncated`.
struct CollapsibleText: View {
    static let collapsedLines = 8

    let text: String
    let isExpanded: Bool
    @Binding var isTruncated: Bool

    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0

    var body: some View {
        DirectionalText(text, lineLimit: isExpanded ? nil : Self.collapsedLines)
            .background(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    DirectionalText(text)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { fullHeight = $0 }
                    DirectionalText(text, lineLimit: Self.collapsedLines)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { collapsedHeight = $0 }
                }
                .hidden()
                .accessibilityHidden(true)
            }
            .onChange(of: fullHeight - collapsedHeight, initial: true) { _, difference in
                isTruncated = difference > 1
            }
    }
}

/// The translation toggle: 12 pt muted, underlined, no background.
private struct UnderlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        UnderlineButtonBody(configuration: configuration)
    }
}

private struct UnderlineButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(Theme.Font.sub)
            .underline()
            .foregroundStyle(isHovered ? Theme.Color.textPrimary : Theme.Color.textMuted)
            .frame(minHeight: 28)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { isHovered = $0 }
            .focusRing(radius: Theme.Radius.kbd)
    }
}

extension AppModel {
    /// A loaded app's summary, or nil while loading or when the id is unknown.
    func summary(for id: AppID) -> AppSummary? {
        guard case let .loaded(apps) = apps else { return nil }
        return apps.first { $0.id == id }
    }
}
