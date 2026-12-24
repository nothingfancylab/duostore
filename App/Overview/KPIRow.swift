import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The four health tiles. Four across when each tile gets 260 pt, otherwise 2 × 2: the width at which
/// "Average rating" and its "App Store" badge fit on one line, so the figures of a row line up.
struct KPIRow: View {
    let overview: OverviewModel
    /// False in first sync, where the tiles show what has arrived and carry no store control.
    var showsStoreControl = true

    private var app: AppModel {
        overview.app
    }

    var body: some View {
        ColumnGrid(minimumWidth: 260) {
            ForEach(OverviewModel.kpiCards, id: \.self) { card in
                tile(card)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("overview.kpi.\(Self.identifier(card))")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Health")
    }

    @ViewBuilder private func tile(_ card: CardID) -> some View {
        switch overview.kpis[card] ?? .loading {
        case let .loaded(kpi):
            if showsStoreControl {
                // The override tag goes in through the store-control slot, not `overridePill:`:
                // `Pill` never truncates, and at the narrowest four-across width it is wider than the tile.
                KPITile(Self.adapted(kpi), coverage: coverage(kpi, card)) {
                    VStack(alignment: .leading, spacing: 8) {
                        storeControl(card)
                        if followsStore(card), let pill = app.overridePill(for: card) {
                            OverrideTag(text: pill)
                        }
                    }
                }
            } else {
                KPITile(Self.adapted(kpi), coverage: coverage(kpi, card))
            }
        case .loading:
            KPIStateTile(title: Self.title(card)) {
                SkeletonBar(width: 120, height: 22)
                SkeletonBar(width: 160, height: 10)
            }
        case let .failed(message):
            KPIStateTile(title: Self.title(card)) {
                Text(message)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Try again") {
                    Task { await overview.load() }
                }
                .buttonStyle(.duostore(.secondary))
                .onAppear { AccessibilityNotification.Announcement("\(Self.title(card)): \(message)").post() }
            }
        }
    }

    /// RevenueCat's figures are for its whole project, so a store choice on that tile would change nothing.
    /// The sample splits them by store.
    private func followsStore(_ card: CardID) -> Bool {
        card != .kpiSubscribers || app.isSampleData
    }

    @ViewBuilder private func storeControl(_ card: CardID) -> some View {
        if followsStore(card) {
            CardStorePicker(app: app, card: card)
        } else {
            // The hidden control keeps the figures of the row on one line.
            CardStorePicker(app: app, card: card)
                .hidden()
                .overlay(alignment: .leading) {
                    Text("All stores")
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textMuted)
                        .help("RevenueCat gives this figure for its whole project")
                }
        }
    }

    private func coverage(_ kpi: KPI, _ card: CardID) -> String? {
        app.coverageBadge(for: kpi, filter: app.effectiveFilter(for: card))
    }

    /// A waiting tile shows its sub line as the note under the skeleton, once, and its extras below.
    static func adapted(_ kpi: KPI) -> KPI {
        guard case .waiting = kpi.value else { return kpi }
        return KPI(title: kpi.title, value: .waiting(kpi.sub), delta: nil, sub: "", extras: kpi.extras,
                   spark: [], provenance: kpi.provenance)
    }

    static func identifier(_ card: CardID) -> String {
        switch card {
        case .kpiRevenue: "revenue"
        case .kpiSubscribers: "subscribers"
        case .kpiDownloads: "downloads"
        case .kpiRating: "rating"
        default: card.rawValue
        }
    }

    static func title(_ card: CardID) -> String {
        switch card {
        case .kpiRevenue: "Net revenue"
        case .kpiSubscribers: "Active subscribers"
        case .kpiDownloads: "Downloads"
        case .kpiRating: "Average rating"
        default: ""
        }
    }
}

/// A tile with the KPI tile's surface for the loading and failed states.
struct KPIStateTile<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            content()
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}
