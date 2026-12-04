import DuostoreCore
import Testing

struct ContrastTests {
    private func rgb(_ hex: String) throws -> RGB {
        try #require(RGB(hex: hex), "invalid hex \(hex)")
    }

    private func ratio(_ text: String, on surface: String) throws -> Double {
        try rgb(text).contrast(against: rgb(surface))
    }

    @Test func blackOnWhiteIsTwentyOne() throws {
        let value = try ratio("#FFFFFF", on: "#000000")
        #expect(abs(value - 21) < 0.01)
    }

    @Test func contrastIsSymmetricAndOneForEqualColours() throws {
        #expect(try abs(ratio("#A3E635", on: "#0B0D0F") - ratio("#0B0D0F", on: "#A3E635")) < 0.0001)
        #expect(try abs(ratio("#15181C", on: "#15181C") - 1) < 0.0001)
    }

    @Test func parsesHexForms() {
        #expect(RGB(hex: "#a3e635") == RGB(hex: "A3E635"))
        #expect(RGB(hex: "#A3E635")?.red == 0xA3)
        #expect(RGB(hex: "#A3E635")?.green == 0xE6)
        #expect(RGB(hex: "#A3E635")?.blue == 0x35)
        #expect(RGB(hex: "#FFF") == nil)
        #expect(RGB(hex: "#GGGGGG") == nil)
        #expect(RGB(hex: "") == nil)
        #expect(RGB(hex: "#A3E6351") == nil)
    }

    @Test func everyPaletteConstantParses() {
        for hex in Palette.all + Palette.appTints {
            #expect(RGB(hex: hex) != nil, "\(hex)")
        }
        #expect(Palette.appTints.count == 7)
    }

    @Test(arguments: [Palette.textPrimary, Palette.textSecondary, Palette.textMuted])
    func bodyTextMeetsAAOnEverySurface(text: String) throws {
        for surface in [Palette.window, Palette.sidebar, Palette.card, Palette.hover] {
            let value = try ratio(text, on: surface)
            #expect(value >= 4.5, "\(text) on \(surface) is \(value)")
        }
    }

    /// Every text colour that carries information, on each surface the app draws it on (mirrors
    /// `Theme.Color`: text tokens on `window`, `sidebar`, `card` and `hover`; pill text on `window`
    /// (top bar) and `card`). WCAG AA for body text: at least 4.5:1. `textDisabled` is left out: it
    /// is used only for disabled buttons and the decorative sync dot.
    /// A new text colour that carries information must be added to `pairs` by hand: the hex
    /// constants carry no role, so the test cannot find it by itself.
    @Test func informationTextMeetsAAWhereItIsUsed() throws {
        let surfaces = [Palette.window, Palette.sidebar, Palette.card, Palette.hover]
        let pairs: [(text: String, surfaces: [String])] = [
            (Palette.textPrimary, surfaces),
            (Palette.textSecondary, surfaces),
            (Palette.textMuted, surfaces),
            (Palette.greenPillText, [Palette.window, Palette.card]),
            (Palette.amberPillText, [Palette.window, Palette.card]),
            (Palette.redPillText, [Palette.window, Palette.card]),
            (Palette.accent, [Palette.window, Palette.card]),
            (Palette.textOnAccent, [Palette.accent, Palette.amber])
        ]
        for pair in pairs {
            for surface in pair.surfaces {
                let value = try ratio(pair.text, on: surface)
                #expect(value >= 4.5, "\(pair.text) on \(surface) is \(value)")
            }
        }
    }

    @Test func textOnAccentMeetsAA() throws {
        #expect(try ratio(Palette.textOnAccent, on: Palette.accent) >= 4.5)
        #expect(try ratio(Palette.textOnAccent, on: Palette.accentHover) >= 4.5)
    }

    @Test(arguments: [
        Palette.greenPillText, Palette.amberPillText, Palette.redPillText,
        Palette.green, Palette.amber, Palette.red, Palette.accent
    ])
    func statusTextMeetsAAOnCard(text: String) throws {
        let value = try ratio(text, on: Palette.card)
        #expect(value >= 4.5, "\(text) on card is \(value)")
    }

    /// `#64748B` is for disabled and decorative use only: it does not meet 4.5:1 on a card.
    @Test func disabledTextIsBelowAAOnCard() throws {
        #expect(Palette.textDisabled == "#64748B")
        let value = try ratio(Palette.textDisabled, on: Palette.card)
        #expect(value < 4.5, "\(value)")
    }
}
