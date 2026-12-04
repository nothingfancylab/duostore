import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Release health · 2.4 vs 2.3": each metric for the current and the previous version.
/// Rows whose source is not connected say so, with a link to connect Firebase.
struct ReleaseHealthCard: View {
    let product: ProductModel

    private static let columns: [TableColumns.Column] = [.flex(1.4, minimum: 110), .flex(1), .flex(1)]

    private var title: String {
        guard case let .loaded(snapshot) = product.cards[.health] else { return "Release health" }
        return "Release health · \(snapshot.health.current) vs \(snapshot.health.previous)"
    }

    var body: some View {
        ProductCard(product: product, card: .health, title: title, skeletonRows: 4) { snapshot in
            let health = snapshot.health
            VStack(spacing: 0) {
                TableColumns(columns: Self.columns) {
                    ColumnTitle("Metric")
                    ColumnTitle("Current · \(health.current)", trailing: true)
                    ColumnTitle("Previous · \(health.previous)", trailing: true)
                }
                .padding(.vertical, 8)
                .accessibilityHidden(true)
                ForEach(Array(health.rows.enumerated()), id: \.offset) { _, row in
                    healthRow(row, health: health)
                }
                if health.rows.contains(where: Self.needsCrashlytics) {
                    connectFirebase
                }
            }
            .padding(.horizontal, Theme.Space.cardHorizontal)
            .padding(.bottom, Theme.Space.cardVertical)
        }
        .accessibilityIdentifier("product.health")
    }

    private func healthRow(_ row: HealthRow, health: ReleaseHealth) -> some View {
        TableColumns(columns: Self.columns) {
            Text(row.title)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            cell(row.current, isCurrent: true)
            cell(row.previous, isCurrent: false)
        }
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(row.title)
        .accessibilityValue(
            "\(health.current): \(Self.spoken(row.current)), \(health.previous): \(Self.spoken(row.previous))"
        )
    }

    @ViewBuilder private func cell(_ value: Availability<String>, isCurrent: Bool) -> some View {
        switch value {
        case let .value(text):
            Text(text)
                .font(isCurrent ? Theme.Font.bodyEmphasis : Theme.Font.body)
                .foregroundStyle(isCurrent ? Theme.Color.textPrimary : Theme.Color.textMuted)
                .monospacedDigit()
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case .notConnected:
            NotConnectedCell()
        case .waiting:
            SkeletonBar(width: 40, height: 10)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    private var connectFirebase: some View {
        HStack(spacing: 8) {
            Text("Crash numbers come from Firebase Crashlytics.")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("Connect Firebase") {
                product.app.isConnectSheetPresented = true
            }
            .buttonStyle(LinkButtonStyle())
            .fixedSize()
            .accessibilityIdentifier("product.health.connect")
        }
        .padding(.top, 12)
        .rowDivider()
    }

    private static func needsCrashlytics(_ row: HealthRow) -> Bool {
        row.current == .notConnected(.crashlytics) || row.previous == .notConnected(.crashlytics)
    }

    private static func spoken(_ value: Availability<String>) -> String {
        switch value {
        case let .value(text): text
        case .notConnected: "not connected"
        case .waiting: "waiting for the first sync"
        }
    }
}
