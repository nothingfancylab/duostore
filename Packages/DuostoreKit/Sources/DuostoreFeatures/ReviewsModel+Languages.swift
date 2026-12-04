import DuostoreCore

public extension ReviewsModel {
    /// The English name of a language, via the fixed `en_US` locale; the value itself when unknown.
    nonisolated static func languageName(_ code: String) -> String {
        Format.languageName(code)
    }

    /// One value per display name, sorted by display name; the first value seen wins.
    nonisolated static func uniqueLanguages(_ values: [String]) -> [String] {
        var seen: Set<String> = []
        var unique: [String] = []
        for value in values where seen.insert(languageName(value)).inserted {
            unique.append(value)
        }
        return unique.sorted { languageName($0) < languageName($1) }
    }
}
