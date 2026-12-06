import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Sources when nothing is connected: every source, each with what connecting it finds.
struct EmptySources: View {
    let sources: SourcesModel

    var body: some View {
        Card(padded: false) {
            SectionLabel("Not connected · \(SourceKind.allCases.count)")
                .padding(.horizontal, Theme.Space.cardHorizontal)
                .padding(.top, Theme.Space.cardVertical)
                .padding(.bottom, 8)
            ForEach(SourceKind.allCases, id: \.self) { kind in
                row(kind)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Not connected")
    }

    private func row(_ kind: SourceKind) -> some View {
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
                Text(SourcesModel.setupSummary(kind))
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if sources.isAvailable(kind) {
                Button("Connect") { sources.openConnect(kind) }
                    .buttonStyle(.duostore(.secondary))
                    .accessibilityLabel("Connect \(kind.displayName)")
                    .accessibilityIdentifier("sources.row.\(kind.rawValue).action")
            }
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(kind.displayName)
        .accessibilityIdentifier("sources.row.\(kind.rawValue)")
    }
}
