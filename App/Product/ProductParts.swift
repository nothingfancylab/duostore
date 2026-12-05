import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// A Product card: the Overview card header (title, override tag, store control, "Data source"),
/// then the content for the card's snapshot, or skeleton rows while loading, or the inline failure.
struct ProductCard<Trailing: View, Content: View>: View {
    let product: ProductModel
    let card: CardID
    let title: String
    var skeletonRows = 3
    @ViewBuilder var leadingControls: () -> Trailing
    @ViewBuilder var content: (ProductSnapshot) -> Content

    private var app: AppModel {
        product.app
    }

    private var state: Loadable<ProductSnapshot> {
        product.cards[card] ?? .loading
    }

    var body: some View {
        Card(padded: false) {
            CardHeader(title: title, overrideText: card == .productReviews ? nil : app.overridePill(for: card)) {
                leadingControls()
                if ProductCardRules.showsStorePicker(product, card: card) {
                    CardStorePicker(app: app, card: card)
                }
                if case let .loaded(snapshot) = state, let provenance = snapshot.provenance[card.rawValue] {
                    DataSourceButton(provenance)
                }
            }
            switch state {
            case .loading:
                ForEach(0 ..< skeletonRows, id: \.self) { _ in
                    SkeletonBar(height: 12)
                        .padding(.horizontal, Theme.Space.rowHorizontal)
                        .padding(.vertical, 14)
                        .rowDivider()
                }
            case let .failed(message):
                CardFailure(message: message, card: title) { Task { await product.load() } }
            case let .loaded(snapshot):
                content(snapshot)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

extension ProductCard where Trailing == EmptyView {
    init(
        product: ProductModel,
        card: CardID,
        title: String,
        skeletonRows: Int = 3,
        @ViewBuilder content: @escaping (ProductSnapshot) -> Content
    ) {
        self.init(
            product: product, card: card, title: title, skeletonRows: skeletonRows,
            leadingControls: { EmptyView() }, content: content
        )
    }
}

enum ProductCardRules {
    /// A card's store control shows for an app on both stores. An app on one store hides it, since
    /// the other choices show nothing more; it stays visible while an override is active (overrides
    /// are kept per card, across apps), so the override can be cleared from here.
    @MainActor
    static func showsStorePicker(_ product: ProductModel, card: CardID) -> Bool {
        // The Reviews card follows the top filter, like All reviews (`ProductModel.reviewsFilter`).
        if card == .productReviews {
            return false
        }
        if product.app.cardOverrides[card] != nil {
            return true
        }
        guard let summary = product.summary else { return true }
        return ProductModel.hasSeveralStores(summary)
    }
}

extension ProductModel {
    /// The app from the header snapshot, or from the loaded app list.
    var summary: AppSummary? {
        if case let .loaded(snapshot) = snapshot {
            return snapshot.app
        }
        guard case let .loaded(apps) = app.apps else { return nil }
        return apps.first { $0.id == id }
    }
}

/// An uppercase column title, as in the Overview tables.
struct ColumnTitle: View {
    let text: String
    var trailing = false

    init(_ text: String, trailing: Bool = false) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        Text(text)
            .font(Theme.Font.sectionLabel)
            .tracking(Theme.Font.sectionLabelTracking)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Color.textMuted)
            .lineLimit(2)
            .multilineTextAlignment(trailing ? .trailing : .leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: trailing ? .trailing : .leading)
    }
}

/// A right-aligned, tabular figure that shrinks a little and then truncates; the tooltip keeps it whole.
struct NumberCell: View {
    let text: String
    var emphasis = false

    var body: some View {
        Text(text)
            .font(emphasis ? Theme.Font.bodyEmphasis : Theme.Font.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .help(text)
    }
}

/// A muted "Not connected", right-aligned in a table cell; "Not available" (with the source in the
/// tooltip) when the connected source does not give the value.
struct NotConnectedCell: View {
    var alignment: Alignment = .trailing
    var notAvailableFrom: SourceKind?

    var body: some View {
        if let notAvailableFrom {
            label("Not available").help("Not available from \(notAvailableFrom.displayName)")
        } else {
            label("Not connected")
        }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: alignment)
    }
}

/// An `Availability` money cell: the amount, "Not connected", or a skeleton while waiting.
struct MoneyCell: View {
    let value: Availability<Money>
    var emphasis = false

    var body: some View {
        switch value {
        case let .value(money):
            NumberCell(text: Format.money(money), emphasis: emphasis)
        case .notConnected:
            NotConnectedCell()
        case let .notAvailable(source):
            NotConnectedCell(notAvailableFrom: source)
        case .waiting:
            SkeletonBar(width: 48, height: 10)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }
}

/// "Show all 12" / "Show fewer" under a long table.
struct ShowAllToggle: View {
    let total: Int
    @Binding var showsAll: Bool
    let identifier: String

    var body: some View {
        HStack {
            Button(ProductModel.toggleTitle(total: total, showsAll: showsAll)) {
                showsAll.toggle()
            }
            .buttonStyle(LinkButtonStyle())
            .accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
    }
}
