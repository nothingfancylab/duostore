import AppKit
import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The ⌘K command palette, drawn over the window: a dimmed backdrop and a 680 pt panel 120 pt from
/// the top with the search field, grouped results and the key hints.
///
/// The view exists only while the palette is open. Its model is made once, when it appears (not on
/// every parent body evaluation), so each opening starts with an empty query. Arrow keys move the
/// selection, Return opens it, `esc` or a click on the backdrop closes.
struct PaletteView: View {
    let model: AppModel
    @State private var palette: PaletteModel?

    private static let panelTop: CGFloat = 120
    /// rgba(5, 6, 8, 0.6) from the mock-up.
    private static let backdrop = Color(.sRGB, red: 5 / 255, green: 6 / 255, blue: 8 / 255, opacity: 0.6)

    var body: some View {
        ZStack(alignment: .top) {
            Self.backdrop
                .contentShape(Rectangle())
                .onTapGesture { model.isPalettePresented = false }
                .accessibilityHidden(true)
                .accessibilityIdentifier("palette.backdrop")
            if let palette {
                PalettePanel(palette: palette)
                    .padding(.top, Self.panelTop)
            }
        }
        .onAppear {
            if palette == nil {
                palette = PaletteModel(app: model, listsAllApps: model.paletteListsAllApps)
                model.paletteListsAllApps = false
            }
        }
    }
}

/// The panel itself, over one `PaletteModel`.
private struct PalettePanel: View {
    @Bindable var palette: PaletteModel
    @FocusState private var isSearchFocused: Bool
    @State private var listHeight: CGFloat = 0
    /// Bumped by keyboard-driven selection changes (and new results); hover does not scroll.
    @State private var scrollRequest = 0

    /// The list scrolls beyond this, so the whole panel stays under about 480 pt.
    private static let maxListHeight: CGFloat = 388
    private static let panelWidth: CGFloat = 680

    /// What the result announcement depends on: the result ids, once the first load has applied.
    private struct Announced: Equatable {
        let hasLoaded: Bool
        let ids: [PaletteItem.ID]
    }

    var body: some View {
        VStack(spacing: 0) {
            searchRow
            Rectangle().fill(Theme.Color.border).frame(height: 1)
            list
            Rectangle().fill(Theme.Color.border).frame(height: 1)
            footer
        }
        .frame(width: Self.panelWidth)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.popover))
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.popover))
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.popover)
                .strokeBorder(Theme.Color.borderStrong, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.5), radius: 32, y: 24)
        // A click on the panel's chrome (search row, group labels, footer) gives the field focus back.
        .simultaneousGesture(TapGesture().onEnded { isSearchFocused = true })
        .onExitCommand { close() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Command palette")
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("palette")
        .task(id: palette.app.dataRevision) {
            await palette.load()
        }
        .task { await focusSearch() }
        .background(HostWindowReader { SingleKeyGuard.paletteWindow = $0 })
        .onAppear { SingleKeyGuard.paletteKeys = handle }
        .onDisappear { SingleKeyGuard.paletteKeys = nil }
        .onChange(of: announced, resultsChanged)
    }

    private var announced: Announced {
        Announced(hasLoaded: palette.hasLoaded, ids: palette.flatItems.map(\.id))
    }

    /// New results scroll to the (first) selected row. The first results are announced once the load
    /// applies, then every change of results.
    private func resultsChanged(from old: Announced, to new: Announced) {
        if old.ids != new.ids {
            scrollRequest += 1
        }
        guard new.hasLoaded, old != new else { return }
        AccessibilityNotification.Announcement(Self.resultsText(new.ids.count)).post()
    }

    // MARK: Search

    private var searchRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(Theme.Color.textMuted)
                .accessibilityHidden(true)
            TextField(
                "Command palette",
                text: $palette.query,
                prompt: Text("Jump to an app, a review or an action").foregroundStyle(Theme.Color.textMuted)
            )
            .textFieldStyle(.plain)
            .font(.system(size: 15))
            .foregroundStyle(Theme.Color.textPrimary)
            .focused($isSearchFocused)
            .onKeyPress(.upArrow) { key(.moveUp) }
            .onKeyPress(.downArrow) { key(.moveDown) }
            .onKeyPress(.escape) { key(.escape) }
            // Tab stays in the palette (the key guard also blocks it when the field has no focus).
            .onKeyPress(.tab) { .handled }
            .onSubmit {
                // Return that commits an input method's marked text is not "open".
                guard !Self.searchHasMarkedText else { return }
                palette.activate()
            }
            .accessibilityLabel("Command palette")
            .accessibilityIdentifier("palette.search")
            KeyHint("esc")
                .fixedSize()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }

    // MARK: List

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                listContent
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
            }
            .scrollIndicators(.automatic)
            .frame(height: min(max(listHeight, 1), Self.maxListHeight))
            .onChange(of: scrollRequest) {
                guard let selection = palette.selection else { return }
                proxy.scrollTo(selection)
            }
        }
    }

    private var listContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let empty = palette.emptyText {
                Text(empty)
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textMuted)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("palette.empty")
            } else {
                let offsets = Self.offsets(of: palette.groups)
                ForEach(Array(palette.groups.enumerated()), id: \.element.id) { position, section in
                    sectionView(section, firstIndex: offsets[position])
                }
            }
        }
        .padding(8)
        // Rows never grow past the panel: long names truncate.
        .frame(width: Self.panelWidth)
    }

    private func sectionView(_ section: PaletteSection, firstIndex: Int) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(section.group.rawValue)
                .font(Theme.Font.sectionLabel)
                .tracking(Theme.Font.sectionLabelTracking)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Color.textMuted)
                .padding(EdgeInsets(top: 8, leading: 10, bottom: 4, trailing: 10))
                .accessibilityAddTraits(.isHeader)
            ForEach(Array(section.items.enumerated()), id: \.element.id) { offset, item in
                PaletteRow(
                    item: item,
                    index: firstIndex + offset,
                    isSelected: palette.selection == item.id,
                    onHover: { palette.selection = item.id },
                    onActivate: { palette.activate(item.id) }
                )
                .id(item.id)
            }
        }
        .padding(.bottom, 8)
    }

    /// The flat index of each group's first row, for `palette.row.<index>`.
    private static func offsets(of groups: [PaletteSection]) -> [Int] {
        var offsets: [Int] = []
        var total = 0
        for section in groups {
            offsets.append(total)
            total += section.items.count
        }
        return offsets
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 16) {
            hint(["↑", "↓"], "to move")
            hint(["↵"], "to open")
            hint(["esc"], "to close")
            // The mock-up's "⇧A ⇧G store filter" is left out: those keys type text while the palette is open.
            Spacer(minLength: 0)
        }
        .font(Theme.Font.sub)
        .foregroundStyle(Theme.Color.textMuted)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Up and down arrows move, Return opens, Escape closes")
    }

    private func hint(_ keys: [String], _ text: String) -> some View {
        HStack(spacing: 4) {
            ForEach(keys, id: \.self) { KeyHint($0).fixedSize() }
            Text(text)
        }
    }

    // MARK: Keys

    /// A key from the focused search field. While an input method is composing (marked text), the
    /// key belongs to it: arrows pick candidates and `esc` cancels the composition.
    private func key(_ key: SingleKeyGuard.PaletteKey) -> KeyPress.Result {
        guard !Self.searchHasMarkedText else { return .ignored }
        handle(key)
        return .handled
    }

    /// Also called by `SingleKeyGuard` when the search field has lost focus.
    private func handle(_ key: SingleKeyGuard.PaletteKey) {
        switch key {
        case .escape:
            close()
        case .moveUp:
            palette.moveSelection(-1)
            scrollRequest += 1
        case .moveDown:
            palette.moveSelection(1)
            scrollRequest += 1
        case .activate:
            palette.activate()
        }
    }

    private static var searchHasMarkedText: Bool {
        (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() == true
    }

    private static func resultsText(_ count: Int) -> String {
        switch count {
        case 0: PaletteModel.emptyMessage
        case 1: "1 result"
        default: "\(count) results"
        }
    }

    private func close() {
        palette.app.isPalettePresented = false
    }

    /// Puts keyboard focus in the search field once it is in the window; the control that had focus
    /// can take it back in the same turn, so try again briefly (as the reply composer does).
    private func focusSearch() async {
        for _ in 0 ..< 5 {
            await Task.yield()
            isSearchFocused = true
            try? await Task.sleep(for: .milliseconds(50))
            if isSearchFocused || Task.isCancelled {
                return
            }
        }
    }
}
