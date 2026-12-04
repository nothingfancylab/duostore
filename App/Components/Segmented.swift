import SwiftUI

/// Option height of a `Segmented`.
enum SegmentedSize: Hashable {
    /// 32 pt options, top bar.
    case regular
    /// 28 pt options, on a card.
    case small

    var height: CGFloat {
        self == .regular ? Theme.Size.segmented : Theme.Size.segmentedSmall
    }

    var fontSize: CGFloat {
        self == .regular ? 13 : 12
    }
}

/// A segmented control: options on a card-coloured track with a 1 pt border, radius 8,
/// 2 pt inner padding. Options are 32 pt high (`.regular`, top bar) or 28 pt (`.small`, on a card).
///
/// The group is one keyboard stop; Left and Right arrows move the selection. Each option is
/// exposed to VoiceOver as a button with the selected trait.
struct Segmented<Option: Hashable>: View {
    typealias Size = SegmentedSize

    private let accessibilityLabel: String
    private let options: [Option]
    @Binding private var selection: Option
    private let size: Size
    private let label: (Option) -> String

    @FocusState private var isFocused: Bool

    init(
        _ accessibilityLabel: String,
        options: [Option],
        selection: Binding<Option>,
        size: Size = .regular,
        label: @escaping (Option) -> String
    ) {
        self.accessibilityLabel = accessibilityLabel
        self.options = options
        _selection = selection
        self.size = size
        self.label = label
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                SegmentedOption(
                    title: label(option),
                    isSelected: option == selection,
                    size: size
                ) {
                    selection = option
                }
            }
        }
        .padding(2)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Color.border, lineWidth: 1))
        .fixedSize()
        .focusable()
        .focused($isFocused)
        .focusRing(radius: Theme.Radius.control, isFocused: isFocused)
        .onKeyPress(.leftArrow) { move(by: -1) }
        .onKeyPress(.rightArrow) { move(by: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(accessibilityLabel)
    }

    private func move(by step: Int) -> KeyPress.Result {
        guard let index = options.firstIndex(of: selection) else { return .ignored }
        let next = index + step
        guard options.indices.contains(next) else { return .handled }
        selection = options[next]
        return .handled
    }
}

private struct SegmentedOption: View {
    let title: String
    let isSelected: Bool
    let size: SegmentedSize
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: size.fontSize, weight: .semibold))
                .lineLimit(1)
                .foregroundStyle(isSelected || isHovered ? Theme.Color.textPrimary : Theme.Color.textMuted)
                .padding(.horizontal, 10)
                .frame(minHeight: size.height)
                .background(
                    isSelected ? Theme.Color.hover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.small)
                )
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.small))
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { isHovered = $0 }
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
