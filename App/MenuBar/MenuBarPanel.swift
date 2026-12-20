import AppKit
import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The panel under the menu bar item: the top filter and range, the sync state, four headline figures,
/// the first attention items, the MCP server's state and the ways into the app. A row that points
/// somewhere opens the main window there and closes the panel.
struct MenuBarPanel: View {
    let menuBar: MenuBarModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @Environment(\.dismiss) private var dismiss

    private var app: AppModel {
        menuBar.app
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().overlay(Theme.Color.border)
            if menuBar.isConnected {
                figures
                if menuBar.hasAttention {
                    Divider().overlay(Theme.Color.border)
                    attention
                }
            } else {
                Text(MenuBarModel.emptyText)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, Self.inset)
                    .padding(.vertical, Theme.Space.rowVertical)
                    .accessibilityIdentifier("menuBar.empty")
            }
            if let mcpText = menuBar.mcpText {
                Divider().overlay(Theme.Color.border)
                row(identifier: "menuBar.mcp") {
                    show { app.route = .mcp }
                } content: {
                    Text(mcpText)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                }
            }
            Divider().overlay(Theme.Color.border)
            actions
        }
        .padding(.vertical, 6)
        .frame(width: Theme.Size.popoverWidth)
        .background(Theme.Color.card)
        .preferredColorScheme(.dark)
        .onAppear {
            // The panel can open the main window before the menu bar item's label has appeared.
            SignInPresenter.remember(openWindow)
        }
        .task {
            // Each time the panel opens: the sync label and the MCP client count change without any
            // other change. The reload bumps `dataRevision`, so `MenuBarModel.run()` reloads the figures.
            await app.reload()
        }
    }

    // MARK: Sections

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Duostore")
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(menuBar.headerText)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                Text(app.syncLabel)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .accessibilityIdentifier("menuBar.sync")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await app.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.duostore(.plain))
            .disabled(app.isRefreshing)
            .help("Refresh all sources")
            .accessibilityLabel("Refresh all sources")
            .accessibilityIdentifier("menuBar.refresh")
        }
        .padding(.horizontal, Self.inset)
        .padding(.top, 4)
        .padding(.bottom, Theme.Space.rowVertical)
    }

    private var figures: some View {
        VStack(spacing: 0) {
            ForEach(menuBar.figures) { figure in
                row(identifier: "menuBar.figure.\(figure.id)") {
                    show { menuBar.open(figure) }
                } content: {
                    Text(figure.title)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textSecondary)
                    Spacer(minLength: 8)
                    Text(figure.value)
                        .font(Theme.Font.bodyEmphasis)
                        .monospacedDigit()
                        .foregroundStyle(Theme.Color.textPrimary)
                }
                .help(figure.note ?? "")
                .accessibilityLabel(figure.title)
                .accessibilityValue(figure.value)
            }
        }
        .padding(.vertical, 4)
    }

    private var attention: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("Needs attention \u{00B7} \(menuBar.attentionCount)")
                .padding(.horizontal, Self.inset)
                .padding(.top, Theme.Space.rowVertical)
                .padding(.bottom, 4)
            ForEach(menuBar.attentionItems) { item in
                row(identifier: "menuBar.attention.\(item.id)") {
                    show { menuBar.open(item) }
                } content: {
                    StatusDot(level: item.level, label: AttentionCard.levelName(item.level))
                    Text(item.title)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.bottom, 4)
    }

    private var actions: some View {
        VStack(spacing: 0) {
            row(identifier: "menuBar.open") {
                show {}
            } content: {
                Text("Open Duostore")
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            row(identifier: "menuBar.settings") {
                openSettings()
                NSApp.activate()
                dismiss()
            } content: {
                Text("Settings\u{2026}")
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            row(identifier: "menuBar.quit") {
                NSApp.terminate(nil)
            } content: {
                Text("Quit Duostore")
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                Spacer(minLength: 8)
                Text("\u{2318}Q")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .accessibilityHidden(true)
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.vertical, 4)
    }

    // MARK: Helpers

    /// The panel's horizontal inset; rows highlight from edge to edge inside it.
    private static let inset: CGFloat = 14

    /// Applies a change of place in the app, then shows the main window there and closes the panel.
    private func show(_ change: () -> Void) {
        change()
        SignInPresenter.showMainWindow()
        dismiss()
    }

    private func row(
        identifier: String, action: @escaping () -> Void, @ViewBuilder content: () -> some View
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(PanelRowStyle())
        .accessibilityIdentifier(identifier)
    }
}

/// A full-width panel row that highlights under the pointer, like a menu item.
private struct PanelRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelRow(configuration: configuration)
    }
}

private struct PanelRow: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .padding(.horizontal, 8)
            .frame(minHeight: 28)
            .background(
                isHovered || configuration.isPressed ? Theme.Color.hover : .clear,
                in: RoundedRectangle(cornerRadius: Theme.Radius.small)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
            .padding(.horizontal, 6)
            .onHover { isHovered = $0 }
            .focusRing(radius: Theme.Radius.small)
    }
}
