import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Sources when nothing is connected: the first-release sources to connect, then the ones
/// that come after a store.
struct EmptySources: View {
    let sources: SourcesModel

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            Card(padded: false) {
                SectionLabel("Not connected · \(sources.firstReleaseKinds.count)")
                    .padding(.horizontal, Theme.Space.cardHorizontal)
                    .padding(.top, Theme.Space.cardVertical)
                    .padding(.bottom, 8)
                ForEach(sources.firstReleaseKinds, id: \.self) { kind in
                    row(kind)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Not connected")

            VStack(alignment: .leading, spacing: 4) {
                Text(sources.laterKinds.map(\.displayName).joined(separator: ", "))
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                Text("Add these after a store is connected. They attach to the apps the store found.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(Theme.Space.cardInsets)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
            .accessibilityElement(children: .combine)
        }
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
                Text(sources.setupText(kind))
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
