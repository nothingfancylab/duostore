import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// One source: name and what it gives, account, app chips, status and the action.
/// Wide rows use one line of columns; narrow rows put the account and apps on a second line.
struct SourceRow: View {
    let sources: SourcesModel
    let source: SourceStatus
    let isWide: Bool

    private static let statusWidth: CGFloat = 170
    private static let actionWidth: CGFloat = 84

    @State private var isConfirmingDisconnect = false

    private var app: AppModel {
        sources.app
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            columns
            if let state = sources.analyticsNotice(source) {
                AnalyticsNotice(app: app, state: state, identifier: "sources.row.\(source.kind.rawValue).analytics")
            }
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVerticalLoose)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(source.kind.displayName)
        .accessibilityIdentifier("sources.row.\(source.kind.rawValue)")
        .confirmationDialog(
            "Disconnect \(source.kind.displayName)?", isPresented: $isConfirmingDisconnect
        ) {
            Button("Disconnect", role: .destructive) {
                Task { await sources.disconnect(source.kind) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "The key is removed from this Mac's Keychain and the data Duostore keeps for it on this Mac "
                    + "is deleted. "
                    + "Nothing changes in \(source.kind.displayName)."
            )
        }
    }

    @ViewBuilder
    private var columns: some View {
        if isWide {
            TableColumns(columns: [
                .flex(220, minimum: 160),
                .flex(180, minimum: 120),
                .flex(200, minimum: 150),
                .fixed(Self.statusWidth),
                .fixed(Self.actionWidth)
            ], spacing: 16) {
                nameCell
                accountCell
                AppChips(chips: sources.chips(for: source), identifier: "sources.row.\(source.kind.rawValue).more")
                statusCell
                actionCell
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                TableColumns(columns: [
                    .flex(1, minimum: 160),
                    .fixed(Self.statusWidth),
                    .fixed(Self.actionWidth)
                ], spacing: 16) {
                    nameCell
                    statusCell
                    actionCell
                }
                TableColumns(columns: [.flex(180, minimum: 120), .flex(200, minimum: 150)], spacing: 16) {
                    accountCell
                    AppChips(
                        chips: sources.chips(for: source),
                        identifier: "sources.row.\(source.kind.rawValue).more"
                    )
                }
            }
        }
    }

    private var nameCell: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(source.kind.displayName)
                .font(Theme.Font.bodyEmphasis)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
            Text(SourcesModel.whatItGives(source.kind))
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var accountCell: some View {
        let account = source.account ?? SyncState.notConnected.label
        return Text(account)
            .font(Theme.Font.mono)
            .foregroundStyle(Theme.Color.textMuted)
            .lineLimit(1)
            .truncationMode(.middle)
            .help(account)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("Account: \(account)")
    }

    private var statusCell: some View {
        let text = sources.syncText(source)
        let level = sources.statusLevel(source)
        return HStack(spacing: 8) {
            StatusDot(level: level, label: source.state.label)
            Text(text)
                .font(Theme.Font.body)
                .foregroundStyle(Self.color(level))
                .monospacedDigit()
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(source.detail ?? text)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("sources.row.\(source.kind.rawValue).status")
    }

    @ViewBuilder private var actionCell: some View {
        let action = sources.action(source)
        let canDisconnect = sources.canDisconnect(source)
        let canEdit = sources.canEdit(source)
        if action != nil || canDisconnect {
            VStack(alignment: .trailing, spacing: 4) {
                if let action {
                    Button(action.title) {
                        switch action {
                        case .retry: Task { await sources.retry() }
                        case .connect, .fix: sources.openConnect(source.kind)
                        }
                    }
                    .buttonStyle(.duostore(.secondary))
                    .accessibilityLabel("\(action.title) \(source.kind.displayName)")
                    .accessibilityIdentifier("sources.row.\(source.kind.rawValue).action")
                }
                if canEdit {
                    Button("Edit…") { sources.openEdit(source.kind) }
                        .buttonStyle(LinkButtonStyle())
                        .accessibilityLabel("Edit \(source.kind.displayName)")
                        .accessibilityIdentifier("sources.row.\(source.kind.rawValue).edit")
                }
                if canDisconnect {
                    Button("Disconnect…") { isConfirmingDisconnect = true }
                        .buttonStyle(LinkButtonStyle())
                        .accessibilityLabel("Disconnect \(source.kind.displayName)")
                        .accessibilityIdentifier("sources.row.\(source.kind.rawValue).disconnect")
                }
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            Color.clear.frame(height: 1)
                .accessibilityHidden(true)
        }
    }

    private static func color(_ level: StatusLevel) -> Color {
        switch level {
        case .ok: Theme.Color.textSecondary
        case .warning: Theme.Color.amber
        case .problem: Theme.Color.red
        case .inactive: Theme.Color.textMuted
        }
    }
}

/// The apps that use a source as small chips: at most four, then "+N more" (split by
/// `SourcesModel.chips`). The tooltip lists every name; the "+N more" chip's accessibility label the rest.
struct AppChips: View {
    let chips: AppChipList
    /// The "+N more" chip's identifier.
    let identifier: String

    var body: some View {
        if chips.allNames.isEmpty {
            // No apps use the source: an empty column that still says so. It is as tall as a chip: a 1 pt
            // element makes the contrast audit run past its 15 s limit.
            Color.clear
                .frame(maxWidth: .infinity, minHeight: 18, maxHeight: 18)
                .accessibilityElement()
                .accessibilityLabel("No apps")
                .accessibilityAddTraits(.isStaticText)
        } else {
            list
        }
    }

    private var list: some View {
        FlowLayout(spacing: 4) {
            ForEach(Array(chips.shown.enumerated()), id: \.offset) { _, name in
                chip(name)
            }
            if let more = chips.moreTitle {
                // Reads the names it stands for. The shown chips stay readable: hiding them gives this
                // chip the frame of the whole list, which the contrast audit then measures.
                chip(more)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel("\(more): \(chips.hidden.joined(separator: ", "))")
                    .accessibilityIdentifier(identifier)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(chips.allNames)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Apps")
    }

    private func chip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(Theme.Color.textSecondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 6)
            .frame(maxWidth: 140, minHeight: 18)
            .background(Theme.Color.hover, in: RoundedRectangle(cornerRadius: Theme.Radius.kbd))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.kbd).strokeBorder(Theme.Color.border, lineWidth: 1))
    }
}
