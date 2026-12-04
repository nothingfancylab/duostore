/// Every colour of the design, as `#RRGGBB` strings. The app's theme builds its colours from
/// these, and the contrast tests check the same values.
public enum Palette {
    // MARK: Surfaces

    public static let window = "#0B0D0F"
    /// Sidebar, wells and dashed empty cards.
    public static let sidebar = "#101215"
    /// Cards, segmented controls and popovers.
    public static let card = "#15181C"
    /// Hover, selected, secondary button, skeleton and progress track.
    public static let hover = "#1C2026"
    public static let disabled = "#2A3038"

    // MARK: Borders

    public static let border = "#232830"
    /// Tooltip and dashed borders.
    public static let borderStrong = "#2E343D"
    /// Selected chip and drop zone.
    public static let borderSelected = "#3A414C"

    // MARK: Text

    // A new text colour that carries information also goes in `ContrastTests.informationTextMeetsAAWhereItIsUsed`.

    public static let textPrimary = "#F8FAFC"
    public static let textSecondary = "#CBD5E1"
    /// Muted text and labels.
    public static let textMuted = "#94A3B8"
    /// Disabled and decorative only: below 4.5:1 on cards.
    public static let textDisabled = "#64748B"
    public static let textOnAccent = "#0B0D0F"

    // MARK: Accent

    public static let accent = "#A3E635"
    public static let accentHover = "#BEF264"
    public static let accentBorder = "#3F5A1A"

    // MARK: Status

    public static let green = "#34D399"
    public static let greenPillText = "#6EE7B7"
    public static let greenBorder = "#1F5141"
    public static let amber = "#FBBF24"
    public static let amberPillText = "#FDE68A"
    public static let amberBorder = "#5A4512"
    public static let red = "#F87171"
    public static let redPillText = "#FCA5A5"
    public static let redBorder = "#5A2A2A"
    public static let redTint = "#3A2222"

    /// App tints, indexed by `AppTint.rawValue`.
    public static let appTints = ["#A3E635", "#67E8F9", "#FBBF24", "#C4B5FD", "#FDA4AF", "#93C5FD", "#F0ABFC"]

    /// The hex string for an app tint.
    public static func hex(for tint: AppTint) -> String {
        appTints[tint.rawValue]
    }

    /// Every named constant except the app tints.
    public static let all = [
        window, sidebar, card, hover, disabled,
        border, borderStrong, borderSelected,
        textPrimary, textSecondary, textMuted, textDisabled, textOnAccent,
        accent, accentHover, accentBorder,
        green, greenPillText, greenBorder, amber, amberPillText, amberBorder,
        red, redPillText, redBorder, redTint
    ]
}
