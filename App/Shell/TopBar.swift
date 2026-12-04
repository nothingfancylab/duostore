import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The bar above every screen: breadcrumb, "Sample data" pill, store filter, range and sync.
struct TopBar: View {
    let model: AppModel

    private static let storeOptions: [StoreFilter] = [.all, .only(.appStore), .only(.googlePlay)]

    var body: some View {
        // When the full bar does not fit (near the minimum window width) the ⌘R hint gives way and
        // the gaps tighten, so the breadcrumb and sync label stay readable.
        ViewThatFits(in: .horizontal) {
            bar(showsKeyHint: true, spacing: 12)
            bar(showsKeyHint: false, spacing: 8)
        }
        .padding(.horizontal, Theme.Space.page)
        .padding(.vertical, 12)
        .background(Theme.Color.window)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Theme.Color.border).frame(height: 1)
        }
    }

    private func bar(showsKeyHint: Bool, spacing: CGFloat) -> some View {
        HStack(spacing: spacing) {
            breadcrumb
                .layoutPriority(1)
            Spacer(minLength: 0)
            // Pill and filters keep their full width. The breadcrumb truncates first (a long app
            // name at the minimum window width); the sync label truncates only after it.
            if model.isSampleData {
                Pill("Sample data", style: .warning)
                    .fixedSize()
                    .accessibilityIdentifier("pill.sampleData")
            }
            filters(spacing: spacing)
                .fixedSize()
            syncButton(showsKeyHint: showsKeyHint)
                .layoutPriority(2)
        }
    }

    // MARK: Breadcrumb

    private var breadcrumb: some View {
        HStack(spacing: 6) {
            switch model.route {
            case .overview: current("Overview").fixedSize()
            case .reviews: current("Reviews").fixedSize()
            case .sources: current("Sources").fixedSize()
            case .mcp: current("MCP").fixedSize()
            case let .product(id):
                // At the minimum window width only the app name is shown.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) {
                        Button("Overview") { model.route = .overview }
                            .buttonStyle(.plain)
                            .foregroundStyle(Theme.Color.textMuted)
                            .fixedSize()
                        Text("›")
                            .foregroundStyle(Theme.Color.textMuted)
                            .accessibilityHidden(true)
                        current(model.appName(for: id) ?? "")
                            .fixedSize()
                    }
                    current(model.appName(for: id) ?? "")
                }
            }
        }
        .font(Theme.Font.body)
        .lineLimit(1)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Breadcrumb")
    }

    private func current(_ title: String) -> some View {
        Text(title)
            .foregroundStyle(Theme.Color.textPrimary)
            .truncationMode(.tail)
    }

    // MARK: Filters

    private func filters(spacing: CGFloat) -> some View {
        let enabled = model.filtersEnabled
        return HStack(spacing: spacing) {
            Segmented(
                enabled ? "Store filter for every card on this screen" : "Filters are off until there is data",
                options: Self.storeOptions,
                selection: Binding(
                    get: { model.storeFilter },
                    set: { filter in
                        guard filter != model.storeFilter else { return }
                        model.storeFilter = filter
                        Task { await model.reload() }
                    }
                ),
                label: \.topBarLabel
            )
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .accessibilityIdentifier("topbar.store")

            Segmented(
                enabled ? "Time range for every card on this screen" : "Filters are off until there is data",
                options: DateRangePreset.allCases,
                selection: Binding(
                    get: { model.range },
                    set: { range in
                        guard range != model.range else { return }
                        model.range = range
                        Task { await model.reload() }
                    }
                ),
                label: \.label
            )
            .disabled(!enabled)
            .opacity(enabled ? 1 : 0.45)
            .accessibilityIdentifier("topbar.range")
        }
    }

    // MARK: Sync

    private func syncButton(showsKeyHint: Bool) -> some View {
        // ⌘R is owned by `AppCommands`; the hint here is decorative.
        Button {
            model.refreshInBackground()
        } label: {
            HStack(spacing: 8) {
                syncIndicator
                Text(model.syncLabel)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textMuted)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if showsKeyHint {
                    KeyHint("⌘R")
                        .fixedSize()
                }
            }
        }
        .buttonStyle(.duostore(.outline, size: .regular))
        .disabled(!model.filtersEnabled)
        // The full label is in the tooltip and the accessibility label when the button truncates it.
        .help(syncHelp)
        .accessibilityLabel(model.syncLabel)
        // `lastRefreshError` is a fixed sentence (FailureText), never an error's own text.
        .accessibilityValue(model.lastRefreshError ?? "")
        .accessibilityHint(model.syncTooltip)
        .accessibilityIdentifier("topbar.sync")
    }

    private var syncHelp: String {
        let detail = model.lastRefreshError ?? model.syncTooltip
        return detail.isEmpty ? model.syncLabel : "\(model.syncLabel). \(detail)"
    }

    @ViewBuilder private var syncIndicator: some View {
        if model.isRefreshing {
            ProgressView()
                .controlSize(.mini)
                .frame(width: 12, height: 12)
                .accessibilityLabel("Refreshing")
        } else if let error = model.lastRefreshError {
            StatusDot(level: .warning, label: error)
                .help(error)
        } else {
            Circle()
                .fill(model.filtersEnabled ? Theme.Color.accent : Theme.Color.textDisabled)
                .frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot)
                .accessibilityHidden(true)
        }
    }
}
