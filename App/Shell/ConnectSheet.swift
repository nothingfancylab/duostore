import DuostoreCore
import SwiftUI

/// "Connect a source": the first-release sources, grouped as on the Sources screen. Connecting
/// comes in a later version; the sheet offers the sample data instead.
struct ConnectSheet: View {
    let scenarios: ScenarioController

    @Environment(\.dismiss) private var dismiss

    private static let kinds = SourceKind.allCases.filter(\.isInFirstRelease)

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            Text("Connect a source")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            ForEach(SourceGroup.allCases, id: \.self) { group in
                let kinds = Self.kinds.filter { $0.group == group }
                if !kinds.isEmpty {
                    groupCard(group, kinds: kinds)
                }
            }

            Text("Connecting arrives in a later version. Explore with sample data in the meantime.")
                .font(Theme.Font.body)
                .lineSpacing(Theme.Font.bodyLineSpacing)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Close") { dismiss() }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .keyboardShortcut(.cancelAction)
                Button("Explore with sample data") {
                    scenarios.use(.sample)
                    dismiss()
                }
                .buttonStyle(.duostore(.primary, size: .regular))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(Theme.Space.page)
        .frame(width: 560)
        .background(Theme.Color.sidebar)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Connect a source")
        .accessibilityIdentifier("sheet.connect")
    }

    private func groupCard(_ group: SourceGroup, kinds: [SourceKind]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(group.title)
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.top, 16)
                .padding(.bottom, 8)
            ForEach(kinds, id: \.self) { kind in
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
                }
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.vertical, Theme.Space.rowVerticalLoose)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.Color.border).frame(height: 1)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.title)
    }

    /// What each source brings, as in the empty Overview mock-up.
    private static func gets(_ kind: SourceKind) -> String {
        switch kind {
        case .appStoreConnect: "Finds your iOS and Mac apps. Reviews, sales, version status."
        case .googlePlay: "Finds your Android apps. Reviews, crash rates, installs, earnings."
        case .revenueCat: "Subscribers, trials, subscription revenue."
        case .adMob: "Ad earnings, impressions, RPM."
        case .firebaseAnalytics: "Active users, retention, where users came from."
        case .appleSearchAds, .googleAds, .crashlytics: ""
        }
    }
}
