import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Traffic and acquisition": one row per source, the top eight by downloads (by page views for rows from
/// Apple's analytics reports), with "Show all N" when there are more. Where analytics reports are off or have
/// no data yet, it says so in place, with the button that turns them on.
struct TrafficTable: View {
    @Bindable var product: ProductModel

    static let columns: [TableColumns.Column] = [
        .flex(2, minimum: 140), .flex(1, minimum: 76), .flex(1, minimum: 88), .flex(1, minimum: 92),
        .flex(1, minimum: 96), .flex(1.2, minimum: 120)
    ]

    var body: some View {
        ProductCard(product: product, card: .traffic, title: "Traffic and acquisition") { snapshot in
            if let state = ProductModel.analyticsNotice(snapshot) {
                AnalyticsNotice(app: product.app, state: state, identifier: "product.traffic.analytics")
                    .padding(.horizontal, Theme.Space.rowHorizontal)
                    .padding(.vertical, Theme.Space.cardVertical)
                    .rowDivider()
            }
            if snapshot.traffic.isEmpty {
                if ProductModel.analyticsNotice(snapshot) == nil {
                    CardNote(text: snapshot.analytics == nil
                        ? "No traffic for this store filter." : "No page views in this range.")
                }
            } else if ProductModel.trafficCountsPageViews(snapshot.traffic) {
                PageViewRows(product: product, rows: snapshot.traffic)
            } else {
                headerRow
                let rows = ProductModel.topRows(
                    snapshot.traffic, showAll: product.showsAllTraffic, downloads: \.measure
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

/// Rows from Apple's analytics reports: page views per source type and their share. Revenue and ad spend
/// are not in those reports, so their columns are left out instead of showing "Not available" on every row.
private struct PageViewRows: View {
    @Bindable var product: ProductModel
    let rows: [TrafficRow]

    static let columns: [TableColumns.Column] = [
        .flex(2, minimum: 140),
        .flex(1, minimum: 96),
        .flex(1.2, minimum: 120)
    ]

    var body: some View {
        TableColumns(columns: Self.columns) {
            ColumnTitle("Source")
            ColumnTitle("Page views", trailing: true)
            ColumnTitle("Share of page views")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, 8)
        .rowDivider()
        .accessibilityHidden(true)
        let shown = ProductModel.topRows(rows, showAll: product.showsAllTraffic, downloads: \.measure)
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, row in
            TableColumns(columns: Self.columns) {
                Text(row.source)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(row.source)
                    .frame(maxWidth: .infinity, alignment: .leading)
                NumberCell(text: ProductModel.wholeNumber(row.measure))
                ShareBar(share: row.share)
            }
            .padding(.horizontal, Theme.Space.rowHorizontal)
            .frame(minHeight: 44)
            .rowDivider()
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(row.source)
            .accessibilityValue(ProductModel.trafficSentence(row))
            .accessibilityIdentifier("product.traffic.row.\(index)")
        }
        if ProductModel.needsToggle(total: rows.count) {
            ShowAllToggle(total: rows.count, showsAll: $product.showsAllTraffic, identifier: "product.traffic.toggle")
        }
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
        ShareBar(share: row.share)
    }
}

/// A share as a bar and a percentage.
private struct ShareBar: View {
    let share: Double

    var body: some View {
        HStack(spacing: 8) {
            GeometryReader { proxy in
                Capsule()
                    .fill(Theme.Color.hover)
                    .overlay(alignment: .leading) {
                        Capsule()
                            .fill(Theme.Color.accent)
                            .frame(width: proxy.size.width * min(max(share, 0), 1))
                    }
            }
            .frame(height: 6)
            Text(ProductModel.shareText(share))
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(width: 36, alignment: .trailing)
        }
        .frame(maxWidth: .infinity)
    }
}
