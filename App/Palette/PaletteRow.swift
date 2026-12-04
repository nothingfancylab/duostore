import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// One palette row: a 22 pt icon tile, the title and its hint on one line, and the key hint.
/// Hovering selects it; a click activates it.
struct PaletteRow: View {
    let item: PaletteItem
    let index: Int
    let isSelected: Bool
    let onHover: () -> Void
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            HStack(spacing: 12) {
                PaletteIconTile(icon: item.icon)
                text
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let shortcut = item.shortcut {
                    KeyHint(shortcut)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 40)
            .background(
                isSelected ? Theme.Color.hover : Color.clear,
                in: RoundedRectangle(cornerRadius: Theme.Radius.control)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .onHover { inside in
            if inside {
                onHover()
            }
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("palette.row.\(index)")
    }

    private var text: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let stars = item.stars {
                // A review: its stars, then the first line of the text, then app and store.
                Text(Self.starText(stars))
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .fixedSize()
                Text(item.title)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        // A long app name truncates instead of pushing the review text out.
                        .frame(maxWidth: 240, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
            } else {
                Text(item.title)
                    .font(Theme.Font.bodyEmphasis)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .layoutPriority(1)
                if let subtitle = item.subtitle {
                    Text(subtitle)
                        .font(Theme.Font.body)
                        .foregroundStyle(Theme.Color.textMuted)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        }
    }

    private var accessibilityLabel: String {
        var parts: [String] = []
        if let stars = item.stars {
            parts.append("\(stars) of 5 stars")
        }
        parts.append(item.title)
        if let subtitle = item.subtitle {
            parts.append(subtitle)
        }
        return parts.joined(separator: ", ")
    }

    static func starText(_ stars: Int) -> String {
        let filled = max(0, min(5, stars))
        return String(repeating: "★", count: filled) + String(repeating: "☆", count: 5 - filled)
    }
}

/// The 22 pt square at the start of a row: an app's tint and initial, a review mark or an action glyph.
private struct PaletteIconTile: View {
    let icon: PaletteIcon

    var body: some View {
        Text(glyph)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(ink)
            .frame(width: 22, height: 22)
            .background(fill, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
            .accessibilityHidden(true)
    }

    private var glyph: String {
        switch icon {
        case let .app(_, initial): initial
        case .review: "!"
        case let .action(glyph, _): glyph
        }
    }

    private var fill: Color {
        switch icon {
        case let .app(tint, _): Theme.Color.tint(tint)
        case .review: Theme.Color.redTint
        case .action: Theme.Color.hover
        }
    }

    private var ink: Color {
        switch icon {
        case .app: Theme.Color.textOnAccent
        case .review: Theme.Color.red
        case let .action(_, isAccent): isAccent ? Theme.Color.accent : Theme.Color.textSecondary
        }
    }
}
