/// The writing direction of a string, from its first letter.
public enum TextDirection: Hashable, Sendable {
    case leftToRight
    case rightToLeft

    /// Right to left when the first letter is Hebrew, Arabic, Syriac, Thaana, NKo or another
    /// right-to-left script (or their presentation forms); left to right for any other letter.
    /// Digits, punctuation and spaces are skipped; a string without letters is left to right.
    public static func of(_ text: String) -> TextDirection {
        for scalar in text.unicodeScalars where scalar.properties.isAlphabetic {
            return isRightToLeft(scalar.value) ? .rightToLeft : .leftToRight
        }
        return .leftToRight
    }

    private static func isRightToLeft(_ value: UInt32) -> Bool {
        switch value {
        case 0x0590 ... 0x08FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFF, 0x10800 ... 0x10FFF, 0x1E800 ... 0x1EFFF:
            true
        default:
            false
        }
    }
}
