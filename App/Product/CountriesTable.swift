import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Countries": the top eight by downloads, with "Show all N" when there are more. "To paid"
/// under 5% is amber with a warning glyph, explained by the footnote; "—" when the source does not say.
struct CountriesTable: View {
    @Bindable var product: ProductModel

    static let columns: [TableColumns.Column] = [
        .flex(1.6, minimum: 140), .flex(1, minimum: 76), .flex(1, minimum: 88), .flex(1, minimum: 76)
    ]

    var body: some View {
        ProductCard(product: product, card: .countries, title: "Countries") { snapshot in
            if snapshot.countries.isEmpty {
                CardNote(text: "No countries for this store filter.")
            } else {
                headerRow
                let rows = ProductModel.topRows(
                    snapshot.countries, showAll: product.showsAllCountries, downloads: \.downloads
                )
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    CountryRowView(row: row)
                        .accessibilityIdentifier("product.countries.row.\(index)")
                }
                if ProductModel.needsToggle(total: snapshot.countries.count) {
                    ShowAllToggle(
                        total: snapshot.countries.count,
                        showsAll: $product.showsAllCountries,
                        identifier: "product.countries.toggle"
                    )
                }
                if ProductModel.hasPaidRates(snapshot.countries) {
                    Text("Yellow: many downloads, few paid.")
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.Space.rowHorizontal)
                        .padding(.top, 12)
                        .padding(.bottom, Theme.Space.cardVertical)
                        .rowDivider()
                }
            }
        }
        .accessibilityIdentifier("product.countries")
    }

    private var headerRow: some View {
        TableColumns(columns: Self.columns) {
            ColumnTitle("Country")
            ColumnTitle("Downloads", trailing: true)
            ColumnTitle("Net revenue", trailing: true)
            ColumnTitle("To paid", trailing: true)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, 8)
        .rowDivider()
        .accessibilityHidden(true)
    }
}

private struct CountryRowView: View {
    let row: CountryRow

    var body: some View {
        let name = ProductModel.countryName(row.country)
        let isLow = ProductModel.isLowPaid(row.toPaid)
        TableColumns(columns: CountriesTable.columns) {
            Text(name)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(name)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: ProductModel.wholeNumber(row.downloads))
            NumberCell(text: row.netRevenue.map(Format.money) ?? "—")
            HStack(spacing: 4) {
                if isLow {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9, weight: .bold))
                        .accessibilityHidden(true)
                }
                Text(ProductModel.toPaidText(row.toPaid))
                    .font(Theme.Font.body)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .foregroundStyle(isLow ? Theme.Color.amber : Theme.Color.textPrimary)
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .frame(minHeight: Theme.Size.rowCompact)
        .rowDivider()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(name)
        .accessibilityValue(Self.spoken(row, isLow: isLow))
    }

    private static func spoken(_ row: CountryRow, isLow: Bool) -> String {
        let revenue = row.netRevenue.map(Format.money) ?? "not counted"
        var text = "\(ProductModel.wholeNumber(row.downloads)) downloads, net revenue \(revenue)"
        if row.toPaid != nil {
            text += ", \(ProductModel.toPaidText(row.toPaid)) to paid"
        }
        if isLow {
            text += ", few paid"
        }
        return text
    }
}
