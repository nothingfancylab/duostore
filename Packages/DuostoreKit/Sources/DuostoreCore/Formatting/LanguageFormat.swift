import Foundation

public extension Format {
    /// The English name of a language, via the fixed `en_US` locale: "de" gives "German".
    /// A value that is not a known code (for example "German" itself) is returned unchanged.
    static func languageName(_ code: String) -> String {
        Locale(identifier: "en_US").localizedString(forLanguageCode: code) ?? code
    }
}

public extension ReviewQuery {
    /// True when the query has no language, or `language` has the same English name as the query's
    /// ("de" matches "German"). Every repository filters by language through this.
    func matchesLanguage(_ language: String?) -> Bool {
        guard let wanted = self.language else { return true }
        guard let language else { return false }
        return wanted == language || Format.languageName(wanted) == Format.languageName(language)
    }
}
