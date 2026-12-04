import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The view chips ("Needs reply · 12", "1 and 2 stars · 13", "All · 40"), then the language menu
/// and "Saved replies" on the right.
struct ReviewViewChips: View {
    let model: ReviewsModel

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(ReviewView.allCases, id: \.self) { view in
                let count = model.counts[view]
                FilterChip(
                    isSelected: model.view == view,
                    shape: .capsule,
                    accessibilityLabel: count.map { "\(view.label), \($0)" } ?? view.label
                ) {
                    model.view = view
                    model.composing = nil
                } label: {
                    Text(count.map { "\(view.label) · \(Format.count(Double($0)))" } ?? view.label)
                        .fontWeight(.semibold)
                        .monospacedDigit()
                }
                .accessibilityIdentifier("reviews.view.\(view.rawValue)")
            }
            FlowLayout.Spacer()
            LanguageMenu(model: model)
            SavedRepliesButton(replies: model.savedReplies)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show")
    }
}

/// "All apps" plus one chip per app, each with its count in the current view.
struct ReviewAppChips: View {
    let model: ReviewsModel

    var body: some View {
        FlowLayout(spacing: 6) {
            let total = model.appCounts.map(\.count).reduce(0, +)
            FilterChip(
                isSelected: model.appFilter == nil,
                shape: .rounded,
                accessibilityLabel: "All apps, \(total)"
            ) {
                select(nil)
            } label: {
                chipLabel(name: "All apps", count: total) {
                    Text("∑")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.Color.textMuted)
                        .frame(width: 16, height: 16)
                        .background(Theme.Color.disabled, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .accessibilityIdentifier("reviews.app.all")

            ForEach(model.visibleAppCounts) { entry in
                FilterChip(
                    isSelected: model.appFilter == entry.app.id,
                    shape: .rounded,
                    accessibilityLabel: "\(entry.app.name), \(entry.count)"
                ) {
                    select(entry.app.id)
                } label: {
                    chipLabel(name: entry.app.name, count: entry.count) {
                        AppBadge(app: entry.app, size: .small)
                    }
                }
                .accessibilityIdentifier("reviews.app.\(entry.app.id.rawValue)")
            }

            let overflow = model.overflowAppCounts
            if !overflow.isEmpty {
                Menu {
                    ForEach(overflow) { entry in
                        Button("\(entry.app.name) (\(Format.count(Double(entry.count))))") { select(entry.app.id) }
                    }
                } label: {
                    Text("More apps · \(Format.count(Double(overflow.count)))")
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .buttonStyle(ToolbarButtonStyle())
                .fixedSize()
                .accessibilityLabel("More apps, \(overflow.count)")
                .accessibilityIdentifier("reviews.app.more")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App")
    }

    private func select(_ id: AppID?) {
        model.appFilter = id
        model.composing = nil
    }

    private func chipLabel(name: String, count: Int, @ViewBuilder badge: () -> some View) -> some View {
        HStack(spacing: 6) {
            badge()
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: 180, alignment: .leading)
                .fixedSize(horizontal: true, vertical: false)
            Text(Format.count(Double(count)))
                .foregroundStyle(Theme.Color.textMuted)
                .monospacedDigit()
        }
    }
}

/// "Language: any" — lists the languages present in the reviews, plus "Any".
private struct LanguageMenu: View {
    let model: ReviewsModel

    private var title: String {
        model.language.map { "Language: \(ReviewsModel.languageName($0))" } ?? "Language: any"
    }

    var body: some View {
        Menu {
            item("Any", isSelected: model.language == nil) { model.language = nil }
            if !model.languages.isEmpty {
                Divider()
            }
            ForEach(model.languages, id: \.self) { language in
                item(ReviewsModel.languageName(language), isSelected: model.language == language) {
                    model.language = language
                }
            }
        } label: {
            Text(title)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(ToolbarButtonStyle())
        .fixedSize()
        .accessibilityLabel(title)
        .accessibilityIdentifier("reviews.language")
    }

    private func item(_ name: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if isSelected {
                Label(name, systemImage: "checkmark")
            } else {
                Text(name)
            }
        }
    }
}

// MARK: Chip

enum ChipShape {
    /// The view chips: fully rounded.
    case capsule
    /// The app chips: 6 pt corners.
    case rounded
}

/// A filter chip: a button with the selected trait. Selected chips get the hover fill,
/// the selected border and primary text; the others are transparent with muted text.
struct FilterChip<Label: View>: View {
    let isSelected: Bool
    let shape: ChipShape
    let accessibilityLabel: String
    let action: () -> Void
    @ViewBuilder let label: () -> Label

    var body: some View {
        Button(action: action, label: label)
            .buttonStyle(FilterChipStyle(isSelected: isSelected, shape: shape))
            .accessibilityLabel(accessibilityLabel)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct FilterChipStyle: ButtonStyle {
    let isSelected: Bool
    let shape: ChipShape

    func makeBody(configuration: Configuration) -> some View {
        FilterChipBody(configuration: configuration, isSelected: isSelected, shape: shape)
    }
}

private struct FilterChipBody: View {
    let configuration: ButtonStyleConfiguration
    let isSelected: Bool
    let shape: ChipShape
    @State private var isHovered = false

    private var radius: CGFloat {
        shape == .capsule ? 16 : Theme.Radius.small
    }

    private var fill: Color {
        if isSelected || isHovered {
            return Theme.Color.hover
        }
        return .clear
    }

    var body: some View {
        configuration.label
            .font(Theme.Font.body)
            .foregroundStyle(isSelected ? Theme.Color.textPrimary : Theme.Color.textMuted)
            .padding(.horizontal, shape == .capsule ? 12 : 10)
            .frame(minHeight: Theme.Size.buttonSmall)
            .background(fill, in: RoundedRectangle(cornerRadius: radius))
            .overlay(
                RoundedRectangle(cornerRadius: radius)
                    .strokeBorder(isSelected ? Theme.Color.borderSelected : Theme.Color.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { isHovered = $0 }
            .focusRing(radius: radius)
    }
}

/// "Language: any" and "Saved replies": card fill, border, primary text, regular weight.
struct ToolbarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ToolbarButtonBody(configuration: configuration)
    }
}

private struct ToolbarButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .padding(.horizontal, 12)
            .frame(minHeight: Theme.Size.buttonSmall)
            .background(isHovered ? Theme.Color.hover : Theme.Color.card,
                        in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.small).strokeBorder(Theme.Color.border, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { isHovered = $0 }
            .focusRing(radius: Theme.Radius.small)
    }
}

// MARK: Flow layout

/// Lays children out left to right and wraps onto new lines, like CSS `flex-wrap: wrap`.
/// A `FlowLayout.Spacer()` child takes the free space on its line, pushing the rest to the right.
struct FlowLayout: Layout {
    var spacing: CGFloat

    /// Marks the flexible gap; it has no size of its own.
    struct Spacer: View {
        var body: some View {
            Color.clear.frame(width: 0, height: 0).layoutValue(key: IsSpacer.self, value: true)
        }
    }

    private struct IsSpacer: LayoutValueKey {
        static let defaultValue = false
    }

    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func lines(_ subviews: Subviews, width: CGFloat) -> [Line] {
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let isSpacer = subviews[index][IsSpacer.self]
            let size = isSpacer ? .zero : subviews[index].sizeThatFits(.unspecified)
            let itemWidth = min(size.width, width)
            let last = lines[lines.count - 1]
            if !isSpacer, !last.indices.isEmpty, last.width + spacing + itemWidth > width {
                lines.append(Line())
            }
            var line = lines[lines.count - 1]
            line.width += (line.indices.isEmpty ? 0 : spacing) + itemWidth
            line.height = max(line.height, size.height)
            line.indices.append(index)
            lines[lines.count - 1] = line
        }
        return lines
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache _: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let all = lines(subviews, width: width)
        let height = all.map(\.height).reduce(0, +) + spacing * CGFloat(max(all.count - 1, 0))
        let widest = all.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal _: ProposedViewSize, subviews: Subviews, cache _: inout ()) {
        var top = bounds.minY
        for line in lines(subviews, width: bounds.width) {
            let spacers = line.indices.filter { subviews[$0][IsSpacer.self] }.count
            let free = max(bounds.width - line.width, 0)
            var left = bounds.minX
            for index in line.indices {
                if subviews[index][IsSpacer.self] {
                    subviews[index].place(at: CGPoint(x: left, y: top), proposal: .zero)
                    left += free / CGFloat(spacers) + spacing
                    continue
                }
                let size = subviews[index].sizeThatFits(.unspecified)
                let itemWidth = min(size.width, bounds.width)
                subviews[index].place(
                    at: CGPoint(x: left, y: top + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(width: itemWidth, height: size.height)
                )
                left += itemWidth + spacing
            }
            top += line.height + spacing
        }
    }
}
