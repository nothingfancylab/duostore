import DuostoreCore
import SwiftUI

/// Design tokens. Colours come from `Palette` in Core, the single source of every hex value.
enum Theme {
    enum Color {
        // MARK: Surfaces

        static let window = make(Palette.window)
        /// Sidebar, wells and dashed empty cards.
        static let sidebar = make(Palette.sidebar)
        /// Cards, segmented controls and popovers.
        static let card = make(Palette.card)
        /// Hover, selected, secondary button, skeleton and progress track.
        static let hover = make(Palette.hover)
        static let disabled = make(Palette.disabled)

        // MARK: Borders

        static let border = make(Palette.border)
        /// Tooltip and dashed borders.
        static let borderStrong = make(Palette.borderStrong)
        /// Selected chip and drop zone.
        static let borderSelected = make(Palette.borderSelected)

        // MARK: Text

        static let textPrimary = make(Palette.textPrimary)
        static let textSecondary = make(Palette.textSecondary)
        /// Muted text and labels.
        static let textMuted = make(Palette.textMuted)
        /// Disabled and decorative only: below 4.5:1 on cards.
        static let textDisabled = make(Palette.textDisabled)
        static let textOnAccent = make(Palette.textOnAccent)

        // MARK: Accent

        static let accent = make(Palette.accent)
        static let accentHover = make(Palette.accentHover)
        static let accentBorder = make(Palette.accentBorder)

        // MARK: Status

        static let green = make(Palette.green)
        static let greenPillText = make(Palette.greenPillText)
        static let greenBorder = make(Palette.greenBorder)
        static let amber = make(Palette.amber)
        static let amberPillText = make(Palette.amberPillText)
        static let amberBorder = make(Palette.amberBorder)
        static let red = make(Palette.red)
        static let redPillText = make(Palette.redPillText)
        static let redBorder = make(Palette.redBorder)
        static let redTint = make(Palette.redTint)

        /// The accent colour of an app.
        static func tint(_ tint: AppTint) -> SwiftUI.Color {
            make(Palette.hex(for: tint))
        }

        /// The colour that marks a status level (dots, deltas).
        static func status(_ level: StatusLevel) -> SwiftUI.Color {
            switch level {
            case .ok: green
            case .warning: amber
            case .problem: red
            case .inactive: textMuted
            }
        }

        /// The colour of a change: green up, red down, muted when flat or undefined.
        static func trend(_ trend: Trend?) -> SwiftUI.Color {
            switch trend {
            case .up: green
            case .down: red
            case .flat, nil: textMuted
            }
        }

        private static func make(_ hex: String) -> SwiftUI.Color {
            let rgb = RGB(hex: hex) ?? RGB(red: 0, green: 0, blue: 0)
            return SwiftUI.Color(
                .sRGB,
                red: Double(rgb.red) / 255,
                green: Double(rgb.green) / 255,
                blue: Double(rgb.blue) / 255
            )
        }
    }

    enum Radius {
        /// Keyboard hints and skeleton bars.
        static let kbd: CGFloat = 4
        /// Nav rows and small buttons.
        static let small: CGFloat = 6
        /// Buttons, inputs, segmented controls and tooltips.
        static let control: CGFloat = 8
        static let card: CGFloat = 10
        /// Command palette and popovers.
        static let popover: CGFloat = 12
        static let widget: CGFloat = 22
        static let pill: CGFloat = 999
    }

    enum Space {
        static let page: CGFloat = 24
        static let section: CGFloat = 24
        static let cardGap: CGFloat = 16
        static let cardVertical: CGFloat = 16
        static let cardHorizontal: CGFloat = 20
        static let rowVertical: CGFloat = 10
        static let rowVerticalLoose: CGFloat = 12
        static let rowHorizontal: CGFloat = 20
        static let sidebarWidth: CGFloat = 232
        static let cardInsets = EdgeInsets(
            top: cardVertical,
            leading: cardHorizontal,
            bottom: cardVertical,
            trailing: cardHorizontal
        )
    }

    enum Size {
        static let navRow: CGFloat = 36
        static let topBarControl: CGFloat = 36
        static let segmented: CGFloat = 32
        static let segmentedSmall: CGFloat = 28
        static let buttonSmall: CGFloat = 32
        static let buttonRegular: CGFloat = 36
        static let input: CGFloat = 40
        static let rowCompact: CGFloat = 40
        static let rowRegular: CGFloat = 48
        static let statusDot: CGFloat = 8
        static let progressBar: CGFloat = 4
        static let dataSourceButton: CGFloat = 24
        static let popoverWidth: CGFloat = 300
        static let menuBarPanelWidth: CGFloat = 340
        static let sparklineWidth: CGFloat = 88
        static let sparklineHeight: CGFloat = 28
        static let focusRingWidth: CGFloat = 2
        static let focusRingOffset: CGFloat = 2
    }

    enum Font {
        /// Body text, 13 pt. Pair with `bodyLineSpacing` for a line height of about 1.45.
        static let body = SwiftUI.Font.system(size: 13)
        static let bodyEmphasis = SwiftUI.Font.system(size: 13, weight: .semibold)
        static let bodyLineSpacing: CGFloat = 3
        static let pageTitle = SwiftUI.Font.system(size: 24, weight: .semibold)
        /// Page heading on welcome-style screens.
        static let pageTitleLarge = SwiftUI.Font.system(size: 28, weight: .semibold)
        static let kpiValue = SwiftUI.Font.system(size: 28, weight: .bold)
        static let cardTitle = SwiftUI.Font.system(size: 15, weight: .semibold)
        static let cardTitleLarge = SwiftUI.Font.system(size: 18, weight: .semibold)
        /// Section label, 11 pt bold. Use through `SectionLabel`, which adds uppercase and tracking.
        static let sectionLabel = SwiftUI.Font.system(size: 11, weight: .bold)
        static let sectionLabelTracking: CGFloat = 0.66
        static let sub = SwiftUI.Font.system(size: 12)
        static let subEmphasis = SwiftUI.Font.system(size: 12, weight: .semibold)
        static let reviewBody = SwiftUI.Font.system(size: 14)
        static let pill = SwiftUI.Font.system(size: 11, weight: .semibold)
        /// Ids, keys and keyboard hints.
        static let mono = SwiftUI.Font.system(size: 12, design: .monospaced)
        static let monoSmall = SwiftUI.Font.system(size: 11, design: .monospaced)
    }
}

/// The 2 pt lime focus ring, drawn 2 pt outside the shape, replacing the system ring.
struct FocusRing: ViewModifier {
    let radius: CGFloat
    let isFocused: Bool

    func body(content: Content) -> some View {
        let outset = Theme.Size.focusRingOffset + Theme.Size.focusRingWidth / 2
        content
            .focusEffectDisabled()
            .overlay {
                if isFocused {
                    RoundedRectangle(cornerRadius: radius + outset)
                        .stroke(Theme.Color.accent, lineWidth: Theme.Size.focusRingWidth)
                        .padding(-outset)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// Reads focus from the environment, for views inside a focusable control such as a button.
private struct EnvironmentFocusRing: ViewModifier {
    let radius: CGFloat
    @Environment(\.isFocused) private var isFocused

    func body(content: Content) -> some View {
        content.modifier(FocusRing(radius: radius, isFocused: isFocused))
    }
}

extension View {
    /// Draws the lime focus ring when this view (or the control it is in) has keyboard focus.
    func focusRing(radius: CGFloat) -> some View {
        modifier(EnvironmentFocusRing(radius: radius))
    }

    /// Draws the lime focus ring from an explicit focus state.
    func focusRing(radius: CGFloat, isFocused: Bool) -> some View {
        modifier(FocusRing(radius: radius, isFocused: isFocused))
    }

    /// Body text style: 13 pt, primary colour, line height about 1.45.
    func bodyText() -> some View {
        font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .lineSpacing(Theme.Font.bodyLineSpacing)
    }
}
