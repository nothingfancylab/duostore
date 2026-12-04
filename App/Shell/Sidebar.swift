import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The fixed 232 pt sidebar: app name and sources line, Overview and Reviews, pinned apps,
/// "All apps", and Sources and MCP at the bottom. The real traffic lights sit in its top 28 pt.
/// The pinned rows scroll in the space between the top and bottom rows, so Sources and MCP stay
/// visible at the minimum window height however many apps are pinned.
struct Sidebar: View {
    let model: AppModel

    @State private var isEditingPinned = false
    /// The pinned rows' natural height: the scroll view grows to it, then scrolls.
    @State private var pinnedHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            header
            mainRows
            pinnedSection
                .frame(maxHeight: .infinity, alignment: .top)
            bottomRows
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.topInset)
        .padding(.bottom, 16)
        .frame(width: Theme.Space.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.Color.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.Color.border).frame(width: 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main")
        .accessibilityIdentifier("sidebar")
    }

    /// 28 pt for the traffic lights plus the mock-up's 24 pt gap.
    private static let topInset: CGFloat = 52

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Duostore")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.Color.textPrimary)
            Text(model.sidebarSubline)
                .font(.system(size: 11))
                .foregroundStyle(Theme.Color.textMuted)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .accessibilityElement(children: .combine)
    }

    // MARK: Rows

    private var mainRows: some View {
        VStack(spacing: 2) {
            SidebarRow("Overview", identifier: "sidebar.overview", isSelected: model.route == .overview) {
                model.route = .overview
            } trailing: {
                KeyHint("1")
            }
            SidebarRow("Reviews", identifier: "sidebar.reviews", isSelected: model.route == .reviews) {
                model.route = .reviews
            } trailing: {
                if let count = model.reviewsBadge {
                    Pill(Format.count(Double(count)), style: .count)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Format.count(Double(count)))
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("sidebar.reviews.badge")
                }
                KeyHint("2")
            }
        }
    }

    private var pinnedSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                SectionLabel("Pinned apps")
                Spacer(minLength: 0)
                if !model.allApps.isEmpty {
                    editButton
                }
            }
            .padding(.horizontal, 10)

            if case let .failed(message) = model.apps {
                AppsFailureRow(message: message) {
                    Task { await model.reload() }
                }
            } else if case let .loaded(apps) = model.apps, apps.isEmpty {
                Text("Your apps appear here after you connect App Store Connect or Google Play.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .accessibilityIdentifier("sidebar.pinned.empty")
            } else {
                pinnedRows
            }

            SidebarRow(
                "All apps · \(Format.count(Double(model.allApps.count)))",
                identifier: "sidebar.allApps",
                isSelected: false,
                isMuted: true
            ) {
                model.paletteListsAllApps = true
                model.isPalettePresented = true
            } trailing: {
                KeyHint("⌘K")
            }
        }
    }

    /// Grows with the pins up to the space left, then scrolls.
    private var pinnedRows: some View {
        ScrollView(.vertical) {
            VStack(spacing: 4) {
                ForEach(model.pinnedApps) { app in
                    pinnedRow(app)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { pinnedHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.automatic)
        .frame(maxHeight: pinnedHeight)
        .accessibilityIdentifier("sidebar.pinned")
    }

    private var editButton: some View {
        Button("Edit") {
            isEditingPinned.toggle()
        }
        .buttonStyle(.plain)
        .font(.system(size: 11))
        .foregroundStyle(Theme.Color.textMuted)
        .padding(.horizontal, 4)
        .frame(minHeight: 24)
        .contentShape(Rectangle())
        .accessibilityLabel("Edit pinned apps")
        .accessibilityIdentifier("sidebar.pinned.edit")
        // Below the button: the editor's height is capped so it fits inside the minimum window there.
        .popover(isPresented: $isEditingPinned, arrowEdge: .bottom) {
            PinnedAppsEditor(model: model)
        }
    }

    private func pinnedRow(_ app: AppSummary) -> some View {
        let status = app.worstStatus
        let description = "\(app.name): \(status.sentence)"
        return SidebarRow(
            app.name,
            identifier: "sidebar.app.\(app.id.rawValue)",
            isSelected: model.route == .product(app.id),
            accessibilityValue: status.sentence
        ) {
            model.route = .product(app.id)
        } leading: {
            AppBadge(app: app)
        } trailing: {
            StatusDot(level: status.level, label: description)
        }
        .help(description)
    }

    private var bottomRows: some View {
        VStack(spacing: 2) {
            SidebarRow("Sources", identifier: "sidebar.sources", isSelected: model.route == .sources) {
                model.route = .sources
            }
            SidebarRow("MCP", identifier: "sidebar.mcp", isSelected: model.route == .mcp) {
                model.route = .mcp
            } trailing: {
                MCPIndicator(isOn: model.isMCPOn)
            }
        }
        .padding(.top, 12)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.Color.border).frame(height: 1)
        }
    }
}

// MARK: - Row

/// A 36 pt sidebar row. The title part is the button; trailing accessories (badge, key hint,
/// status) sit beside it as their own accessibility elements and also select the row on click.
private struct SidebarRow<Leading: View, Trailing: View>: View {
    private let title: String
    private let identifier: String
    private let isSelected: Bool
    private let isMuted: Bool
    private let accessibilityValue: String
    private let action: () -> Void
    private let leading: Leading
    private let trailing: Trailing

    @State private var isHovered = false

    init(
        _ title: String,
        identifier: String,
        isSelected: Bool,
        isMuted: Bool = false,
        accessibilityValue: String = "",
        action: @escaping () -> Void,
        @ViewBuilder leading: () -> Leading = { EmptyView() },
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.identifier = identifier
        self.isSelected = isSelected
        self.isMuted = isMuted
        self.accessibilityValue = accessibilityValue
        self.action = action
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        HStack(spacing: 10) {
            Button(action: action) {
                HStack(spacing: 10) {
                    leading
                    Text(title)
                        .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(titleColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.leading, 10)
                .frame(maxWidth: .infinity, minHeight: Theme.Size.navRow, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(SidebarButtonStyle())
            .accessibilityLabel(title)
            .accessibilityValue(accessibilityValue)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
            .accessibilityIdentifier(identifier)

            HStack(spacing: 10) {
                trailing
            }
            .padding(.trailing, 10)
            .frame(minHeight: Theme.Size.navRow)
            .contentShape(Rectangle())
            .onTapGesture(perform: action)
        }
        .background(
            isSelected || isHovered ? Theme.Color.hover : .clear,
            in: RoundedRectangle(cornerRadius: Theme.Radius.small)
        )
        .onHover { isHovered = $0 }
    }

    private var titleColor: Color {
        if isSelected {
            return Theme.Color.textPrimary
        }
        return isMuted ? Theme.Color.textMuted : Theme.Color.textSecondary
    }
}

private struct SidebarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.85 : 1)
            .focusRing(radius: Theme.Radius.small)
    }
}

/// The MCP server state: a filled lime dot when on, a grey ring when off.
private struct MCPIndicator: View {
    let isOn: Bool

    var body: some View {
        Group {
            if isOn {
                Circle().fill(Theme.Color.accent)
            } else {
                // Muted, not the decorative grey: the ring says the server is off.
                Circle().strokeBorder(Theme.Color.textMuted, lineWidth: 1.5)
            }
        }
        .frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot)
        .accessibilityElement()
        .accessibilityLabel(isOn ? "MCP server is on" : "MCP server is off")
        .accessibilityAddTraits(.isImage)
    }
}

// MARK: - Failure

/// Shown instead of the pinned apps when the app list could not be loaded.
private struct AppsFailureRow: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                StatusDot(level: .problem, label: "Problem")
                Text(message)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Button("Try again", action: retry)
                .buttonStyle(.duostore(.outline))
                .accessibilityLabel("Try loading the apps again")
                .accessibilityIdentifier("sidebar.apps.retry")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sidebar.apps.failed")
    }
}

// MARK: - Model helpers

extension AppModel {
    /// Every loaded app; empty while loading.
    var allApps: [AppSummary] {
        guard case let .loaded(apps) = apps else { return [] }
        return apps
    }

    /// "7 apps · App Store and Google Play", or "No sources connected".
    var sidebarSubline: String {
        guard case let .loaded(apps) = apps else { return " " }
        guard filtersEnabled || !apps.isEmpty else { return "No sources connected" }
        let count = apps.count == 1 ? "1 app" : "\(apps.count) apps"
        let present = Set(apps.flatMap { $0.listings.map(\.store) })
        let stores = Store.allCases.filter(present.contains).map(\.displayName)
        guard !stores.isEmpty else { return count }
        return "\(count) · \(stores.joined(separator: " and "))"
    }
}
