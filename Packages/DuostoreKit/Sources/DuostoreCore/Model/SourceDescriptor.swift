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
        /// A key typed or pasted as text, such as an API key. It is entered in a secure field, never shown,
        /// never logged, never filled in again on the edit form and never editable.
        case secret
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
    /// The value can be changed on a connected source ("Edit…") without choosing the key again.
    public let isEditable: Bool

    public init(
        id: String, label: String, help: String, kind: Kind, isOptional: Bool = false,
        placeholder: String = "", link: SourceLink? = nil, isEditable: Bool = false
    ) {
        self.id = id
        self.label = label
        self.help = help
        self.kind = kind
        self.isOptional = isOptional
        self.placeholder = placeholder
        self.link = link
        self.isEditable = isEditable
    }
}

/// How connecting proves who the person is, besides the form's values.
public enum SourceSignIn: Hashable, Sendable {
    /// The form's values are enough.
    case none
    /// The person signs in with `provider` in the browser after the form is filled; the primary button reads
    /// "Sign In with <provider>…".
    case browser(provider: String)
}

/// What the connect form needs to know about a source.
public struct SourceDescriptor: Hashable, Sendable {
    public let kind: SourceKind
    public let fields: [SourceField]
    /// The sentence shown when a chosen key file cannot be a key (too large, not text).
    public let invalidKeyMessage: String
    /// What the source gives and its limits, in a sentence or two under the form's title; empty for none.
    public let note: String
    /// What to do in the source's console before filling the form, one step per line.
    public let steps: [String]
    /// The pages those steps mention, in the order of the steps, then the source's own guide.
    public let links: [SourceLink]
    public let signIn: SourceSignIn

    public init(
        kind: SourceKind, fields: [SourceField], invalidKeyMessage: String, note: String = "",
        steps: [String] = [], links: [SourceLink] = [], signIn: SourceSignIn = .none
    ) {
        self.signIn = signIn
        self.kind = kind
        self.fields = fields
        self.invalidKeyMessage = invalidKeyMessage
        self.note = note
        self.steps = steps
        self.links = links
    }

    /// True when a connected source can be edited: at least one field is editable.
    public var canEdit: Bool {
        fields.contains(where: \.isEditable)
    }
}
