import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Ad revenue": the ad source's estimated earnings and impressions of the ad apps matched to this app, for
/// the top store filter and range. Shown only when there are any; the note says they are estimates and that
/// they stay beside net revenue.
struct AdsCard: View {
    let product: ProductModel

    private static let columns: [TableColumns.Column] = [.flex(1.4, minimum: 110), .flex(1)]

    var body: some View {
        if case let .loaded(snapshot) = product.snapshot, let ads = snapshot.ads {
            Card(padded: false) {
                CardHeader(title: "Ad revenue", overrideText: nil) {
                    DataSourceButton(Self.provenance(product))
                }
                VStack(spacing: 0) {
                    row("Estimated earnings", identifier: "product.ads.earnings") {
                        MoneyCell(value: ads.earnings, emphasis: true)
                    }
                    row("Impressions", identifier: "product.ads.impressions") {
                        NumberCell(text: Format.count(ads.impressions))
                    }
                    Text(ProductModel.adsNote)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                        .rowDivider()
                        .accessibilityIdentifier("product.ads.note")
                }
                .padding(.horizontal, Theme.Space.cardHorizontal)
                .padding(.bottom, Theme.Space.cardVertical)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Ad revenue")
            .accessibilityIdentifier("product.ads")
        }
    }

    private func row(_ title: String, identifier: String, @ViewBuilder value: () -> some View) -> some View {
        TableColumns(columns: Self.columns) {
            Text(title)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            value()
        }
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    @MainActor
    private static func provenance(_ product: ProductModel) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "AdMob, the ad apps linked to this app"),
            ProvenanceRow(label: "Stores", text: product.topFilter.topBarLabel),
            ProvenanceRow(label: "Range", text: product.app.range.longLabel)
        ])
    }
}
