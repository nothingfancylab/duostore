import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Product pulse": one row per app on the card's store filter. A row opens the product.
struct PulseTable: View {
    enum Style {
        /// App, Stores, Status, Net revenue, Downloads, Rating, To reply, Trend.
        case full
        /// First sync: App, Stores, then three placeholders while store numbers arrive.
        case syncing
    }

    let overview: OverviewModel
    var style: Style = .full

    private var app: AppModel {
        overview.app
    }

    private var filter: StoreFilter {
        app.effectiveFilter(for: .pulse)
    }

    /// The mock-up's fractions, with minimums so the numeric headers stay whole at 1100 pt
    /// ("Net revenue" and "To reply" wrap onto two lines when narrow).
    static let fullColumns: [TableColumns.Column] = [
        .flex(1.6, minimum: 140), .flex(1.1, minimum: 90), .flex(1.5, minimum: 100),
        .flex(0.9, minimum: 64), .flex(0.9, minimum: 88), .flex(0.6, minimum: 56), .flex(0.6, minimum: 48),
        .fixed(96)
    ]
    static let syncingColumns: [TableColumns.Column] = [
        .flex(1.6, minimum: 170), .flex(1.4), .flex(1), .flex(1), .flex(1)
    ]

    var body: some View {
        Card(padded: false) {
            if style == .full {
                CardHeader(title: "Product pulse", overrideText: app.overridePill(for: .pulse)) {
                    CardStorePicker(app: app, card: .pulse)
                    DataSourceButton(OverviewProvenance.pulse(
                        filter, range: app.range, ads: overview.adRevenueRow(range: app.range.longLabel)
                    ))
                }
            } else {
                CardHeader(title: "Product pulse", overrideText: nil) { EmptyView() }
            }
            content
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Product pulse")
        .accessibilityIdentifier("overview.pulse")
    }

    @ViewBuilder private var content: some View {
        switch overview.pulse {
        case .loading:
            ForEach(0 ..< 4, id: \.self) { _ in
                SkeletonBar(height: 12)
                    .padding(.horizontal, Theme.Space.rowHorizontal)
                    .padding(.vertical, 18)
                    .rowDivider()
            }
        case let .failed(message):
            CardFailure(message: message, card: "Product pulse") { Task { await overview.load() } }
        case let .loaded(rows) where rows.isEmpty:
            CardNote(text: "No app is on this store.")
        case let .loaded(rows):
            if style == .full {
                headerRow
            }
            ForEach(rows) { row in
                switch style {
                case .full: fullRow(row)
                case .syncing: syncingRow(row)
                }
            }
        }
    }

    private var headerRow: some View {
        TableColumns(columns: Self.fullColumns) {
            columnTitle("App")
            columnTitle("Stores")
            columnTitle("Status")
            columnTitle("Net revenue", trailing: true)
            columnTitle("Downloads", trailing: true)
            columnTitle("Rating", trailing: true)
            columnTitle("To reply", trailing: true)
            columnTitle("Trend")
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, 8)
        .rowDivider()
        .accessibilityHidden(true)
    }

    private func columnTitle(_ text: String, trailing: Bool = false) -> some View {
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

    private func fullRow(_ row: PulseRow) -> some View {
        let status = Self.status(of: row.app, filter: filter)
        return Button {
            app.route = .product(row.app.id)
        } label: {
            TableColumns(columns: Self.fullColumns) {
                appCell(row.app)
                StoreTags(stores: Self.stores(of: row.app, filter: filter))
                HStack(spacing: 8) {
                    StatusDot(level: status.level, label: status.text)
                    Text(status.text)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .help(status.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                availabilityCell(row.netRevenue, emphasis: true) { Format.money($0) }
                availabilityCell(row.downloads) { Format.count($0) }
                ratingCell(row.rating)
                Text(Format.count(Double(row.toReply)))
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(row.toReply > 0 ? Theme.Color.amber : Theme.Color.textMuted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                trendCell(row.trend)
            }
            .monospacedDigit()
            .padding(.horizontal, Theme.Space.rowHorizontal)
            .padding(.vertical, 6)
            .frame(minHeight: Theme.Size.rowRegular)
            .contentShape(Rectangle())
        }
        .buttonStyle(PulseRowStyle())
        .rowDivider()
        .accessibilityLabel(Self.accessibilityLabel(row, status: status.text, filter: filter))
        .accessibilityIdentifier("overview.pulse.\(row.app.id.rawValue)")
    }

    private func syncingRow(_ row: PulseRow) -> some View {
        Button {
            app.route = .product(row.app.id)
        } label: {
            TableColumns(columns: Self.syncingColumns) {
                appCell(row.app)
                Text(Self.stores(of: row.app, filter: filter).map(\.displayName).joined(separator: ", "))
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                placeholder(0.7)
                placeholder(0.6)
                placeholder(0.4)
            }
            .padding(.horizontal, Theme.Space.rowHorizontal)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(PulseRowStyle())
        .rowDivider()
        .accessibilityLabel("\(row.app.name), numbers are coming in")
        .accessibilityIdentifier("overview.pulse.\(row.app.id.rawValue)")
    }

    private func placeholder(_ fraction: CGFloat) -> some View {
        GeometryReader { proxy in
            SkeletonBar(width: proxy.size.width * fraction, height: 10)
        }
        .frame(height: 10)
    }

    private func appCell(_ app: AppSummary) -> some View {
        HStack(spacing: 10) {
            AppBadge(app: app, size: .large)
            Text(app.name)
                .font(Theme.Font.bodyEmphasis)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(app.name)
    }

    @ViewBuilder private func availabilityCell<Value>(
        _ value: Availability<Value>,
        emphasis: Bool = false,
        format: (Value) -> String
    ) -> some View {
        switch value {
        case let .value(value):
            // Very large figures shrink a little, then truncate; the tooltip and the row label keep the full value.
            Text(format(value))
                .font(emphasis ? Theme.Font.bodyEmphasis : Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help(format(value))
        case .notConnected:
            Text("Not connected")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
        case let .notAvailable(source):
            Text("Not available")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help("Not available from \(source.displayName)")
        case let .waiting(note):
            // Not a skeleton: a monthly report can take weeks, which is not loading.
            Text("Waiting")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .help(note)
        }
    }

    private func ratingCell(_ rating: Double?) -> some View {
        HStack(spacing: 4) {
            Text(rating.map(Format.rating) ?? "—")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
            if rating != nil {
                Text("★")
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.amber)
                    .accessibilityHidden(true)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    @ViewBuilder private func trendCell(_ trend: [DayValue]) -> some View {
        let rising = Self.isRising(trend)
        if trend.isEmpty {
            Text("—")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Sparkline(trend, tint: rising ? Theme.Color.green : Theme.Color.red)
                .frame(width: Theme.Size.sparklineWidth)
        }
    }
}

// MARK: Row facts

extension PulseTable {
    /// Compares the mean of the last week with the first week, so one noisy day does not flip it.
    static func isRising(_ trend: [DayValue]) -> Bool {
        let span = min(7, trend.count / 2)
        guard span > 0 else { return true }
        let first = trend.prefix(span).map(\.value).reduce(0, +)
        let last = trend.suffix(span).map(\.value).reduce(0, +)
        return last >= first
    }

    struct Status {
        let level: StatusLevel
        let text: String
    }

    /// The stores the app is on within `filter`, once each, in `Store.allCases` order.
    static func stores(of app: AppSummary, filter: StoreFilter) -> [Store] {
        Store.allCases.filter { store in
            filter.includes(store) && app.stores.contains(store)
        }
    }

    /// The most severe listing within `filter`: "App Store 2.4.1 · Waiting for review", or "Live · 2.4".
    static func status(of app: AppSummary, filter: StoreFilter) -> Status {
        let listings = app.listings.filter { filter.includes($0.store) }
        guard let worst = listings.max(by: { rank($0.status.level) < rank($1.status.level) }) else {
            // On a store whose version status is not read (Google Play), say only that.
            let unread = app.unlistedStores.contains(where: filter.includes)
            return Status(level: .inactive, text: unread ? "Status not read" : "Not on this store")
        }
        if worst.status == .live {
            return Status(level: .ok, text: "Live · \(worst.version)")
        }
        return Status(
            level: worst.status.level,
            text: "\(worst.store.displayName) \(worst.version) · \(worst.status.label)"
        )
    }

    private static func rank(_ level: StatusLevel) -> Int {
        switch level {
        case .problem: 3
        case .warning: 2
        case .ok: 1
        case .inactive: 0
        }
    }

    static func accessibilityLabel(_ row: PulseRow, status: String, filter: StoreFilter) -> String {
        var parts = [
            row.app.name,
            stores(of: row.app, filter: filter).map(\.displayName).joined(separator: " and "),
            status
        ]
        if case let .value(money) = row.netRevenue {
            parts.append("net revenue \(Format.money(money))")
        }
        if case let .value(downloads) = row.downloads {
            parts.append("\(Format.count(downloads)) downloads")
        }
        if let rating = row.rating {
            parts.append("rating \(Format.rating(rating))")
        }
        parts.append("\(Format.count(Double(row.toReply))) to reply")
        return parts.joined(separator: ", ")
    }
}

/// The small store chips in the Stores column; they stack when the column is narrow.
private struct StoreTags: View {
    let stores: [Store]

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 4) { tags }
            VStack(alignment: .leading, spacing: 4) { tags }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var tags: some View {
        ForEach(stores, id: \.self) { store in
            Text(store.displayName)
                .font(.system(size: 11))
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(minHeight: 18)
                .background(Theme.Color.hover, in: RoundedRectangle(cornerRadius: Theme.Radius.kbd))
                .overlay(RoundedRectangle(cornerRadius: Theme.Radius.kbd).strokeBorder(
                    Theme.Color.border,
                    lineWidth: 1
                ))
        }
    }
}

/// A table row: hover surface, the lime ring for keyboard focus.
private struct PulseRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PulseRowBody(configuration: configuration)
    }
}

private struct PulseRowBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .background(isHovered || configuration.isPressed ? Theme.Color.hover : .clear)
            .onHover { isHovered = $0 }
            .focusRing(radius: 0)
    }
}
