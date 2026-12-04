import DuostoreCore
import SwiftUI

/// The look of a `Pill`.
enum PillStyle: Hashable, CaseIterable {
    /// Green text and border: "Live", "Read only".
    case ok // swiftlint:disable:this identifier_name
    /// Amber text and border: "Sample data", "Sends to the store", "Waiting for review".
    case warning
    /// Red text and border: "Rejected".
    case problem
    /// Secondary text, default border: "Draft", other neutral facts.
    case neutral
    /// Lime text and dark lime border.
    case accent
    /// Amber fill with dark text: counts such as the Reviews badge in the sidebar.
    case count

    init(level: StatusLevel) {
        switch level {
        case .ok: self = .ok
        case .warning: self = .warning
        case .problem: self = .problem
        case .inactive: self = .neutral
        }
    }

    var foreground: Color {
        switch self {
        case .ok: Theme.Color.greenPillText
        case .warning: Theme.Color.amberPillText
        case .problem: Theme.Color.redPillText
        case .neutral: Theme.Color.textSecondary
        case .accent: Theme.Color.accent
        case .count: Theme.Color.textOnAccent
        }
    }

    var border: Color {
        switch self {
        case .ok: Theme.Color.greenBorder
        case .warning: Theme.Color.amberBorder
        case .problem: Theme.Color.redBorder
        case .neutral: Theme.Color.border
        case .accent: Theme.Color.accentBorder
        case .count: .clear
        }
    }

    var fill: Color {
        self == .count ? Theme.Color.amber : .clear
    }
}

/// A capsule label: 11 pt semibold, line height 18, padding 0×8, radius 999.
/// The text itself carries the meaning, so colour is never the only signal.
struct Pill: View {
    private let text: String
    private let style: PillStyle

    init(_ text: String, level: StatusLevel) {
        self.init(text, style: PillStyle(level: level))
    }

    init(_ text: String, style: PillStyle) {
        self.text = text
        self.style = style
    }

    var body: some View {
        Text(text)
            .font(Theme.Font.pill)
            .monospacedDigit()
            .foregroundStyle(style.foreground)
            .lineLimit(1)
            .padding(.horizontal, style == .count ? 7 : 8)
            .frame(minHeight: 18)
            .background(style.fill, in: Capsule())
            .overlay(Capsule().strokeBorder(style.border, lineWidth: 1))
            .fixedSize()
    }
}
