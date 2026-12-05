import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Overview when nothing is connected: "No data yet", what fills each tile, and the sources to connect.
struct EmptyOverview: View {
    let overview: OverviewModel
    let scenarios: ScenarioController

    private var app: AppModel {
        overview.app
    }

    private static let kinds = SourceKind.allCases.filter(\.isInFirstRelease)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            hero
            ColumnGrid {
                ForEach(OverviewModel.kpiCards, id: \.self) { card in
                    DashedKPICard(title: KPIRow.title(card), sub: sub(for: card))
                        .accessibilityIdentifier("overview.kpi.\(KPIRow.identifier(card))")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("What fills each card")
            FlexRow(minimumWidths: [560, 320], weights: [2, 1]) {
                connectList
                explainer
            }
        }
    }

    private var hero: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 24) {
                heroText
                Spacer(minLength: 0)
                heroButtons
            }
            VStack(alignment: .leading, spacing: 16) {
                heroText
                heroButtons
            }
        }
        .padding(Theme.Space.page)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Get started")
    }

    private var heroText: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("No data yet")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(
                "Setup was skipped, so nothing is connected. Connect App Store Connect or Google Play first: "
                    + "that is how this app finds your apps. Everything else adds numbers to them."
            )
            .font(Theme.Font.body)
            .lineSpacing(Theme.Font.bodyLineSpacing)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 460, alignment: .leading)
        }
        .frame(minWidth: 320, alignment: .leading)
    }

    private var heroButtons: some View {
        HStack(spacing: 8) {
            Button("Explore with sample data") { scenarios.use(.sample) }
                .buttonStyle(.duostore(.outline, size: .regular))
                .accessibilityIdentifier("overview.empty.sample")
            Button("Resume setup") { app.isConnectSheetPresented = true }
                .buttonStyle(.duostore(.secondary, size: .regular))
                .accessibilityIdentifier("overview.empty.resume")
            Button("Connect App Store Connect") { app.isConnectSheetPresented = true }
                .buttonStyle(.duostore(.primary, size: .regular))
                .accessibilityIdentifier("overview.empty.connect")
        }
        .fixedSize()
    }

    private func sub(for card: CardID) -> String {
        if case let .loaded(kpi) = overview.kpis[card] {
            return kpi.sub
        }
        return ""
    }

    private var connectList: some View {
        Card(padded: false) {
            CardHeader(title: "Connect a source", overrideText: nil) { EmptyView() }
            ForEach(Self.kinds, id: \.self) { kind in
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Text(kind.displayName)
                                .font(Theme.Font.bodyEmphasis)
                                .foregroundStyle(Theme.Color.textPrimary)
                            if kind.group == .stores {
                                Pill("Start here", style: .accent)
                            }
                        }
                        Text(Self.gets(kind))
                            .font(Theme.Font.sub)
                            .foregroundStyle(Theme.Color.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Connect") { app.isConnectSheetPresented = true }
                        .buttonStyle(.duostore(.secondary))
                        .accessibilityLabel("Connect \(kind.displayName)")
                }
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.vertical, Theme.Space.rowVerticalLoose)
                .rowDivider()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connect a source")
    }

    private var explainer: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Product pulse")
            Text(
                "Every app you have on the App Store and Google Play shows up here as a row, "
                    + "with its status, revenue, downloads and rating."
            )
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            SectionLabel("Needs your attention")
                .padding(.top, 8)
            Text("Rejected versions, reviews waiting for a reply and sync problems show up here.")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dashedCard()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("What the cards show")
    }

    /// What each source brings, as on the connect sheet.
    private static func gets(_ kind: SourceKind) -> String {
        switch kind {
        case .appStoreConnect: "Finds your iOS and Mac apps. Reviews, sales, version status."
        case .googlePlay: "Reviews of the Android apps you name, and replies to them."
        case .revenueCat: "Subscribers, trials, subscription revenue."
        case .adMob: "Estimated ad earnings and impressions per app."
        case .firebaseAnalytics: "Active users and sessions per app stream, and version adoption."
        case .appleSearchAds, .googleAds, .crashlytics: ""
        }
    }
}

/// A KPI placeholder before any source is connected: dashed border, "—" and what it needs.
private struct DashedKPICard: View {
    let title: String
    let sub: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title)
            Text("—")
                .font(Theme.Font.kpiValue)
                .foregroundStyle(Theme.Color.borderSelected)
                .accessibilityHidden(true)
            Text(sub)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Space.cardInsets)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dashedCard()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(title): no data. \(sub)")
    }
}

private extension View {
    /// The sidebar surface with a dashed strong border, for cards that wait for a source.
    func dashedCard() -> some View {
        background(Theme.Color.sidebar, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.card)
                    .strokeBorder(Theme.Color.borderStrong, style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
            )
    }
}
