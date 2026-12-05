import Foundation

/// The one place a client name is cleaned, before it is stored, logged or shown.
enum ClientName {
    static let characterLimit = 40
    static let byteLimit = 120
    /// Longer input is not read past this many scalars.
    static let scalarLimit = 4096

    /// Control characters (Cc), line and paragraph separators (Zl, Zp) become a space; format
    /// characters (Cf: bidi overrides, zero-width characters) are dropped. Runs of whitespace
    /// collapse to one space, the result is trimmed, capped at 40 Characters and 120 UTF-8 bytes
    /// (never inside a Character), and trimmed again. Empty becomes nil.
    static func clean(_ name: String?) -> String? {
        guard let name else { return nil }
        let capped = trimmed(collapsed(name), limitCharacters: characterLimit, limitBytes: byteLimit)
        return capped.isEmpty ? nil : capped
    }

    /// `base` with " 2", " 3" … added until no name in `existing` matches (ignoring case).
    /// The base is shortened so the suffix still fits the limits.
    static func unique(_ base: String, among existing: [String]) -> String {
        let taken = Set(existing.map { $0.lowercased() })
        if !taken.contains(base.lowercased()) {
            return base
        }
        var number = 2
        while true {
            let suffix = " \(number)"
            let room = trimmed(
                base,
                limitCharacters: characterLimit - suffix.count,
                limitBytes: byteLimit - suffix.utf8.count
            )
            let candidate = (room + suffix).trimmingCharacters(in: .whitespaces)
            if !taken.contains(candidate.lowercased()) {
                return candidate
            }
            number += 1
        }
    }

    private static func collapsed(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars.prefix(scalarLimit) {
            switch scalar.properties.generalCategory {
            case .format:
                continue
            case .control, .lineSeparator, .paragraphSeparator, .spaceSeparator:
                pendingSpace = true
            default:
                if pendingSpace, !out.isEmpty {
                    out.append(" ")
                }
                pendingSpace = false
                out.append(scalar)
            }
        }
        return String(out)
    }

    private static func trimmed(_ text: String, limitCharacters: Int, limitBytes: Int) -> String {
        var out = ""
        var bytes = 0
        var count = 0
        for character in text {
            let size = String(character).utf8.count
            if count + 1 > limitCharacters || bytes + size > limitBytes {
                break
            }
            out.append(character)
            count += 1
            bytes += size
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}
