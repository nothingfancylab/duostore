import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Traffic and acquisition": one row per source, the top eight by downloads, with
/// "Show all N" when there are more.
struct TrafficTable: View {
    @Bindable var product: ProductModel

    static let columns: [TableColumns.Column] = [
        .flex(2, minimum: 140), .flex(1, minimum: 76), .flex(1, minimum: 88), .flex(1, minimum: 92),
        .flex(1, minimum: 96), .flex(1.2, minimum: 120)
    ]

    var body: some View {
        ProductCard(product: product, card: .traffic, title: "Traffic and acquisition") { snapshot in
            if snapshot.traffic.isEmpty {
                CardNote(text: "No traffic for this store filter.")
            } else {
                headerRow
                let rows = ProductModel.topRows(
                    snapshot.traffic, showAll: product.showsAllTraffic, downloads: \.downloads
                )
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    TrafficRowView(row: row)
                        .accessibilityIdentifier("product.traffic.row.\(index)")
                }
                if ProductModel.needsToggle(total: snapshot.traffic.count) {
                    ShowAllToggle(
                        total: snapshot.traffic.count,
                        showsAll: $product.showsAllTraffic,
                        identifier: "product.traffic.toggle"
                    )
                }
            }
        }
        .accessibilityIdentifier("product.traffic")
    }

    private var headerRow: some View {
        TableColumns(columns: Self.columns) {
            ColumnTitle("Source")
            ColumnTitle("Downloads", trailing: true)
            ColumnTitle("Net revenue", trailing: true)
            ColumnTitle("Ad spend", trailing: true)
            ColumnTitle("ROAS", trailing: true)
            ColumnTitle("Share of downloads")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, 8)
        .rowDivider()
        .accessibilityHidden(true)
    }
}

private struct TrafficRowView: View {
    let row: TrafficRow

    var body: some View {
        TableColumns(columns: TrafficTable.columns) {
            Text(row.source)
                .font(Theme.Font.bodyEmphasis)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(row.source)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: ProductModel.wholeNumber(row.downloads))
            MoneyCell(value: row.netRevenue)
            MoneyCell(value: row.adSpend)
            roasCell
            shareCell
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .frame(minHeight: 44)
        .rowDivider()
        // One sentence per row, as in Countries.
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(row.source)
        .accessibilityValue(ProductModel.trafficSentence(row))
    }

    @ViewBuilder private var roasCell: some View {
        if case let .value(roas)? = row.roas {
            let above = ProductModel.isAboveBreakEven(roas)
            HStack(spacing: 3) {
                // The arrow tells above from below without colour.
                Image(systemName: above ? "arrow.up" : "arrow.down")
                    .font(.system(size: 10, weight: .bold))
                Text(ProductModel.roasText(row.roas))
                    .font(Theme.Font.bodyEmphasis)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(above ? Theme.Color.green : Theme.Color.red)
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else if case .waiting? = row.roas {
            SkeletonBar(width: 40, height: 10)
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            // "organic" (no ad spend) or "Not connected".
            Text(ProductModel.roasText(row.roas))
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var shareCell: some View {
        HStack(spacing: 8) {
            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.Color.hover)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Theme.Color.accent)
                            .frame(width: proxy.size.width * min(max(row.share, 0), 1))
                    }
            }
            .frame(height: 6)
            Text(ProductModel.shareText(row.share))
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 36, alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
    }
}
