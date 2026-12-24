import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Usage": the users of the analytics streams matched to this app, one row per stream, for the top store
/// filter and range. Shown only when there is a stream. Streams are never added up: a person can use both.
struct UsageCard: View {
    let product: ProductModel

    private static let columns: [TableColumns.Column] = [
        .flex(1.2, minimum: 80), .flex(1, minimum: 84), .flex(1, minimum: 76), .flex(1, minimum: 68)
    ]

    var body: some View {
        if case let .loaded(snapshot) = product.snapshot, !snapshot.usageStreams.isEmpty {
            Card(padded: false) {
                CardHeader(title: "Usage", overrideText: nil) {
                    DataSourceButton(Self.provenance(product))
                }
                VStack(spacing: 0) {
                    headerRow
                    ForEach(Array(snapshot.usageStreams.enumerated()), id: \.element.streamID) { index, stream in
                        row(stream)
                            .accessibilityIdentifier("product.usage.row.\(index)")
                    }
                    Text(ProductModel.usageNote)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 12)
                        .rowDivider()
                        .accessibilityIdentifier("product.usage.note")
                }
                .padding(.horizontal, Theme.Space.cardHorizontal)
                .padding(.bottom, Theme.Space.cardVertical)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Usage")
            .accessibilityIdentifier("product.usage")
        }
    }

    private var headerRow: some View {
        TableColumns(columns: Self.columns) {
            ColumnTitle("Stream")
            ColumnTitle("Active a day", trailing: true)
            ColumnTitle("New users", trailing: true)
            ColumnTitle("Sessions", trailing: true)
        }
        .padding(.vertical, 8)
        .rowDivider()
        .accessibilityHidden(true)
    }

    private func row(_ stream: StreamUsage) -> some View {
        let active = stream.averageActiveUsers.map(Format.average) ?? "—"
        return TableColumns(columns: Self.columns) {
            Text(stream.platform)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .help(stream.name)
                .frame(maxWidth: .infinity, alignment: .leading)
            NumberCell(text: active)
            NumberCell(text: Format.count(stream.newUsers))
            NumberCell(text: Format.count(stream.sessions))
        }
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stream.platform)
        .accessibilityValue(
            "\(active) active a day, \(Format.count(stream.newUsers)) new users, "
                + "\(Format.count(stream.sessions)) sessions"
        )
    }

    @MainActor
    private static func provenance(_ product: ProductModel) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(
                label: "Source",
                text: "Firebase Analytics, the data streams with this app’s bundle ID or package name"
            ),
            ProvenanceRow(label: "Stores", text: product.topFilter.topBarLabel),
            ProvenanceRow(label: "Range", text: product.app.range.longLabel),
            ProvenanceRow(label: "Days", text: "The property’s own reporting days, up to yesterday")
        ])
    }
}
