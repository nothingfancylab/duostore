import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The app's 44 pt icon, name and one pill per store listing ("App Store 2.4.1 Waiting for review").
struct ProductHeader: View {
    let product: ProductModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            identity
            if case let .failed(message) = product.snapshot, !product.isUnavailable {
                HStack(spacing: 8) {
                    StatusDot(level: .warning, label: "Warning")
                    Text(message)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                    Button("Try again") { Task { await product.load() } }
                        .buttonStyle(.duostore(.secondary))
                }
            }
        }
        .accessibilityElement(children: .contain)
        // Not the app's name: the title inside reads it right after.
        .accessibilityLabel("App and store listings")
        .accessibilityIdentifier("product.header")
    }

    private var identity: some View {
        HStack(alignment: .center, spacing: 16) {
            if let summary = product.summary {
                ProductIcon(app: summary)
                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.name)
                        .font(Theme.Font.pageTitle)
                        .tracking(-0.24)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(summary.name)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("product.title")
                    FlowLayout(spacing: 6) {
                        ForEach(Array(summary.listings.enumerated()), id: \.offset) { _, listing in
                            ListingPill(listing: listing)
                        }
                    }
                }
            } else {
                SkeletonBar(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 8) {
                    SkeletonBar(width: 160, height: 20)
                    SkeletonBar(width: 240, height: 14)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// The app's initial on its tint, 44 pt with a 10 pt radius. Decorative.
private struct ProductIcon: View {
    let app: AppSummary

    var body: some View {
        Text(app.name.first.map { String($0).uppercased() } ?? "?")
            .font(.system(size: 20, weight: .bold))
            .foregroundStyle(Theme.Color.textOnAccent)
            .frame(width: 44, height: 44)
            .background(Theme.Color.tint(app.tint), in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .accessibilityHidden(true)
    }
}

/// One store listing: status mark, store, version and status, in a rounded pill.
private struct ListingPill: View {
    let listing: StoreListing

    private var text: String {
        "\(listing.store.displayName) \(listing.version) \(listing.status.label)"
    }

    private var source: String {
        switch listing.store {
        case .appStore: "Source: App Store Connect version status"
        case .googlePlay: "Source: Google Play production track"
        }
    }

    var body: some View {
        HStack(spacing: 6) {
            StatusDot(level: listing.status.level, label: listing.status.label)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 1)
        .frame(minHeight: 20)
        .background(Theme.Color.card, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.Color.border, lineWidth: 1))
        .help(source)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(text)
    }
}
