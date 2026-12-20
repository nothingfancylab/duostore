import AppKit
import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The panel under the menu bar item: the top filter and range, the sync state, four headline figures
/// as tiles with their change and a sparkline, one "Needs attention" row, the MCP server's state and
/// the ways into the app on one line. A tile or row that points somewhere opens the main window there
/// and closes the panel.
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
        .frame(width: Theme.Size.menuBarPanelWidth)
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

    /// Two tiles per row; both tiles in a row take the taller one's height.
    private var figures: some View {
        let figures = menuBar.figures
        return Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach(Array(stride(from: 0, to: figures.count, by: 2)), id: \.self) { start in
                GridRow {
                    ForEach(figures[start ..< min(start + 2, figures.count)]) { figure in
                        row(identifier: "menuBar.figure.\(figure.id)") {
                            show { menuBar.open(figure) }
                        } content: {
                            MenuBarTile(figure)
                        }
                        .help(figure.note ?? "")
                        .accessibilityLabel(figure.title)
                        .accessibilityValue(figure.accessibilityValue)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, 4)
    }

    /// One row for all attention items, with the most severe level's dot; it opens the first item.
    private var attention: some View {
        let level = menuBar.attentionLevel ?? .warning
        return row(identifier: "menuBar.attention") {
            show {
                if let first = menuBar.firstAttentionItem {
                    menuBar.open(first)
                }
            }
        } content: {
            StatusDot(level: level, label: AttentionCard.levelName(level))
            Text("Needs attention \u{00B7} \(menuBar.attentionCount)")
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .accessibilityHidden(true)
        }
        .accessibilityLabel("Needs attention")
        .accessibilityValue("\(menuBar.attentionCount), \(AttentionCard.levelName(level))")
    }

    /// The ways into the app on one line: "Open Duostore" on the left, "Settings…" and "Quit" on the right.
    private var actions: some View {
        HStack(spacing: 0) {
            action("Open Duostore", identifier: "menuBar.open") {
                show {}
            }
            Spacer(minLength: 0)
            action("Settings\u{2026}", identifier: "menuBar.settings") {
                openSettings()
                NSApp.activate()
                dismiss()
            }
            action("Quit", identifier: "menuBar.quit") {
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
            .help("Quit Duostore (\u{2318}Q)")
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

    /// A button that is as wide as its title, with the panel rows' highlight.
    private func action(_ title: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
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
