import DuostoreFeatures
import SwiftUI

/// All reviews when nothing is connected: "No reviews to show", the two Connect buttons and
/// the note that Google Play only sends the last 7 days.
struct EmptyReviews: View {
    let app: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ReviewBubbleIcon()
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            Text("No reviews to show")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Reviews come from App Store Connect and Google Play. Connect one, and reviews for all your "
                    + "apps on that store appear here, ready to reply to."
            )
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 480, alignment: .leading)
            HStack(spacing: 8) {
                Button("Connect App Store Connect") { app.isConnectSheetPresented = true }
                    .buttonStyle(.duostore(.primary, size: .regular))
                    .accessibilityIdentifier("reviews.empty.connectAppStore")
                Button("Connect Google Play") { app.isConnectSheetPresented = true }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .accessibilityIdentifier("reviews.empty.connectPlay")
            }
            Text(
                "Google Play only sends reviews from the last 7 days. Older ones build up on this Mac after you connect."
            )
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("No reviews to show")
        .accessibilityIdentifier("reviews.empty")
    }
}

/// An empty list in a connected account, e.g. "Nothing here. Every review in this view has a reply."
struct EmptyReviewView: View {
    let message: String

    var body: some View {
        Text(message)
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
            .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
            .accessibilityIdentifier("reviews.viewEmpty")
    }
}

/// The list could not be loaded: a warning, the sentence and "Try again".
struct ReviewsLoadFailure: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            StatusDot(level: .warning, label: "Warning")
            Text(message)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Try again", action: retry)
                .buttonStyle(.duostore(.secondary))
                .accessibilityIdentifier("reviews.retry")
        }
        .padding(Theme.Space.cardInsets)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reviews could not load")
        .accessibilityIdentifier("reviews.error")
    }
}

/// The 40 pt speech bubble from the mock-up: a rounded box with a tail and two text lines.
private struct ReviewBubbleIcon: View {
    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / 40
            var path = Path(roundedRect: CGRect(x: 5, y: 8, width: 30, height: 20), cornerRadius: 4)
            path.move(to: CGPoint(x: 12, y: 28))
            path.addLine(to: CGPoint(x: 12, y: 34))
            path.addLine(to: CGPoint(x: 19, y: 28))
            path.move(to: CGPoint(x: 12, y: 16))
            path.addLine(to: CGPoint(x: 28, y: 16))
            path.move(to: CGPoint(x: 12, y: 21))
            path.addLine(to: CGPoint(x: 22, y: 21))
            context.stroke(
                path.applying(CGAffineTransform(scaleX: scale, y: scale)),
                with: .color(Theme.Color.borderSelected),
                lineWidth: 1.6
            )
        }
    }
}
