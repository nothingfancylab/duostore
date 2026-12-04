import Foundation

public extension String {
    /// The text as search compares it: case-, diacritic- and width-insensitive, trimmed, with inner
    /// runs of whitespace collapsed to one space. Folding uses a fixed locale, so "İstanbul" becomes
    /// "istanbul" whatever the user's locale is, and Turkish dotless "ı" folds to "i" as well.
    var searchFolded: String {
        let folded = folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Self.searchFoldLocale
        )
        .replacingOccurrences(of: "ı", with: "i")
        return folded.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static let searchFoldLocale = Locale(identifier: "en_US_POSIX")
}
