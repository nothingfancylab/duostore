import SwiftUI

/// The app's button styles. Use as `.buttonStyle(.duostore(.primary))` or
/// `.buttonStyle(.duostore(.secondary, size: .regular))`.
struct DuostoreButtonStyle: ButtonStyle {
    enum Kind: Hashable, CaseIterable {
        /// Lime fill, dark text, weight 700: the one main action ("Send", "+ New token").
        case primary
        /// Raised fill, default border, primary text: "Reply", "Copy address".
        case secondary
        /// Transparent with a default border, primary text: "Turn off", the sync button.
        case outline
        /// Transparent, no border, muted text: "Cancel", "Edit".
        case plain
        /// Transparent with a default border, red text: "Revoke".
        case destructive
    }

    enum Size: Hashable, CaseIterable {
        /// 32 pt high, radius 6, padding 12: buttons inside cards and rows.
        case small
        /// 36 pt high, radius 8, padding 14: top bar and section actions.
        case regular

        var height: CGFloat {
            self == .small ? Theme.Size.buttonSmall : Theme.Size.buttonRegular
        }

        var radius: CGFloat {
            self == .small ? Theme.Radius.small : Theme.Radius.control
        }

        var horizontalPadding: CGFloat {
            self == .small ? 12 : 14
        }
    }

    let kind: Kind
    let size: Size

    func makeBody(configuration: Configuration) -> some View {
        DuostoreButtonBody(configuration: configuration, kind: kind, size: size)
    }
}

extension ButtonStyle where Self == DuostoreButtonStyle {
    static func duostore(_ kind: DuostoreButtonStyle.Kind, size: DuostoreButtonStyle.Size = .small) -> Self {
        DuostoreButtonStyle(kind: kind, size: size)
    }
}

private struct DuostoreButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: DuostoreButtonStyle.Kind
    let size: DuostoreButtonStyle.Size

    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(.system(size: 13, weight: weight))
            .monospacedDigit()
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .primary ? size.horizontalPadding + 2 : size.horizontalPadding)
            .frame(minHeight: size.height)
            .background(background, in: RoundedRectangle(cornerRadius: size.radius))
            .overlay {
                if hasBorder {
                    RoundedRectangle(cornerRadius: size.radius).strokeBorder(Theme.Color.border, lineWidth: 1)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: size.radius))
            .opacity(configuration.isPressed ? 0.85 : 1)
            .onHover { isHovered = $0 }
            .focusRing(radius: size.radius)
    }

    private var weight: Font.Weight {
        switch kind {
        case .primary: .bold
        case .plain: .regular
        default: .semibold
        }
    }

    private var hasBorder: Bool {
        switch kind {
        case .secondary, .outline, .destructive: true
        case .primary, .plain: false
        }
    }

    private var foreground: Color {
        guard isEnabled else { return Theme.Color.textDisabled }
        switch kind {
        case .primary: return Theme.Color.textOnAccent
        case .secondary, .outline: return Theme.Color.textPrimary
        case .plain: return isHovered ? Theme.Color.textPrimary : Theme.Color.textMuted
        case .destructive: return Theme.Color.red
        }
    }

    private var background: Color {
        guard isEnabled else {
            return kind == .primary || kind == .secondary ? Theme.Color.disabled : .clear
        }
        switch kind {
        case .primary: return isHovered ? Theme.Color.accentHover : Theme.Color.accent
        case .secondary: return Theme.Color.hover
        case .outline, .destructive: return isHovered ? Theme.Color.hover : .clear
        case .plain: return .clear
        }
    }
}
