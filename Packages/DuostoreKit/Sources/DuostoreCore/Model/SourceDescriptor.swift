import Foundation

/// One value the person enters to connect a source.
public struct SourceField: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case text
        /// A key file with one of these extensions ("p8"); its text is never shown.
        case keyFile(extensions: [String])
    }

    public let id: String
    public let label: String
    public let help: String
    public let kind: Kind
    /// An optional field may stay empty; the form does not ask for it.
    public let isOptional: Bool

    public init(id: String, label: String, help: String, kind: Kind, isOptional: Bool = false) {
        self.id = id
        self.label = label
        self.help = help
        self.kind = kind
        self.isOptional = isOptional
    }
}

/// What the connect form needs to know about a source.
public struct SourceDescriptor: Hashable, Sendable {
    public let kind: SourceKind
    public let fields: [SourceField]
    /// The sentence shown when a chosen key file cannot be a key (too large, not text).
    public let invalidKeyMessage: String

    public init(kind: SourceKind, fields: [SourceField], invalidKeyMessage: String) {
        self.kind = kind
        self.fields = fields
        self.invalidKeyMessage = invalidKeyMessage
    }
}
