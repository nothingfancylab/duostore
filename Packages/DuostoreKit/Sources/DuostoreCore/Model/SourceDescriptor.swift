import Foundation

/// A page of the source's own console the form can open, such as where a key is created.
public struct SourceLink: Hashable, Sendable {
    public let title: String
    public let url: URL

    public init(title: String, url: URL) {
        self.title = title
        self.url = url
    }
}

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
    /// An invented example of the value's shape, shown while the field is empty.
    public let placeholder: String
    /// The page where the value is found.
    public let link: SourceLink?

    public init(
        id: String, label: String, help: String, kind: Kind, isOptional: Bool = false,
        placeholder: String = "", link: SourceLink? = nil
    ) {
        self.id = id
        self.label = label
        self.help = help
        self.kind = kind
        self.isOptional = isOptional
        self.placeholder = placeholder
        self.link = link
    }
}

/// What the connect form needs to know about a source.
public struct SourceDescriptor: Hashable, Sendable {
    public let kind: SourceKind
    public let fields: [SourceField]
    /// The sentence shown when a chosen key file cannot be a key (too large, not text).
    public let invalidKeyMessage: String
    /// What to do in the source's console before filling the form, one step per line.
    public let steps: [String]
    /// The page where those steps start.
    public let stepsLink: SourceLink?
    /// The source's own guide to those steps.
    public let guideLink: SourceLink?

    public init(
        kind: SourceKind, fields: [SourceField], invalidKeyMessage: String,
        steps: [String] = [], stepsLink: SourceLink? = nil, guideLink: SourceLink? = nil
    ) {
        self.kind = kind
        self.fields = fields
        self.invalidKeyMessage = invalidKeyMessage
        self.steps = steps
        self.stepsLink = stepsLink
        self.guideLink = guideLink
    }
}
