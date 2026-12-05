import DuostoreCore
import Foundation

/// What the RevenueCat Keychain item holds: the secret API key (version 2) and, when the key reads several
/// projects, the id of the one to show. Never logged, never shown.
struct RevenueCatCredentials: Codable, Equatable, Sendable {
    let apiKey: String
    let projectID: String?

    /// Throws `SourceError.invalidKey` for a key that cannot be a secret key, and a `SourceFailure` for a
    /// project id that cannot be one. An empty project id is none.
    init(apiKey: String, projectID: String?) throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSecretKey(key) else { throw SourceError.invalidKey }
        let project = projectID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard project.isEmpty || Self.isProjectID(project) else { throw Self.badProjectID }
        self.apiKey = key
        self.projectID = project.isEmpty ? nil : project
    }

    static let badProjectID = SourceFailure(
        "This is not a RevenueCat project ID. Copy it from RevenueCat › Project settings › General; it starts with "
            + "“proj”."
    )

    /// A secret key starts with "sk_" and has only letters, digits, "_" and "-", so it can never change the
    /// request's header. A public key (it starts with "appl_", "goog_" and so on) is not one.
    static func isSecretKey(_ text: String) -> Bool {
        text.hasPrefix("sk_") && (8 ... 200).contains(text.count) && text.unicodeScalars.allSatisfy(isIDCharacter)
    }

    /// Letters, digits, "_" and "-" only, so it can be put in a path as it is.
    static func isProjectID(_ text: String) -> Bool {
        (1 ... 64).contains(text.count) && text.unicodeScalars.allSatisfy(isIDCharacter)
    }

    private static func isIDCharacter(_ scalar: Unicode.Scalar) -> Bool {
        scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "-")
    }
}
