import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The main screen. Shows nothing until the first load, then one of three modes:
/// empty (nothing connected), first sync, or the full Overview.
struct OverviewScreen: View {
    let scenarios: ScenarioController
    @State private var overview: OverviewModel

    init(model: AppModel, scenarios: ScenarioController) {
        self.scenarios = scenarios
        _overview = State(initialValue: OverviewModel(app: model))
    }

    private var app: AppModel {
        overview.app
    }

    /// Everything that changes what the cards show.
    private struct ReloadKey: Hashable {
        let revision: Int
        let store: StoreFilter
        let range: DateRangePreset
        let overrides: [CardID: StoreFilter]
    }

    private var reloadKey: ReloadKey {
        ReloadKey(revision: app.dataRevision, store: app.storeFilter, range: app.range, overrides: app.cardOverrides)
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                if overview.hasLoaded {
                    header
                    modeContent
                }
            }
            .padding(Theme.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .background(Theme.Color.window)
        .task(id: reloadKey) {
            await overview.load()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.overview")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text("Overview")
                .font(Theme.Font.pageTitle)
                .tracking(-0.24)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let subline {
                Text(subline)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textMuted)
                    .lineLimit(1)
            }
        }
    }

    private var subline: String? {
        let apps: [AppSummary] = if case let .loaded(all) = app.apps {
            all
        } else {
            []
        }
        switch overview.mode {
        case .empty:
            return nil
        case .firstSync:
            return "\(counted(apps.count, "app", "apps")) found · numbers are coming in"
        case .normal:
            let shown = apps.filter { summary in summary.listings.contains { app.storeFilter.includes($0.store) } }
            return "\(counted(shown.count, "app", "apps")) · \(app.storeFilter.topBarLabel) · \(app.range.longLabel)"
        }
    }

    @ViewBuilder private var modeContent: some View {
        switch overview.mode {
        case .empty:
            EmptyOverview(overview: overview, scenarios: scenarios)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("overview.empty")
        case .firstSync:
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                if let progress = overview.firstSync {
                    FirstSyncCard(progress: progress)
                }
                KPIRow(overview: overview, showsStoreControl: false)
                PulseTable(overview: overview, style: .syncing)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("First sync")
            .accessibilityIdentifier("overview.firstSync")
        case .normal:
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                KPIRow(overview: overview)
                FlexRow(minimumWidths: [320, 800], weights: [1, 2.4]) {
                    AttentionCard(overview: overview)
                    PulseTable(overview: overview)
                }
                WaitingReviewsCard(overview: overview)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Summary")
            .accessibilityIdentifier("overview.normal")
        }
    }
}
