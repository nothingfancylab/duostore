/// A store a listing can live on.
public enum Store: String, CaseIterable, Codable, Hashable, Sendable {
    case appStore
    case googlePlay

    public var displayName: String {
        switch self {
        case .appStore: "App Store"
        case .googlePlay: "Google Play"
        }
    }

    /// Google Play rejects replies longer than about this many characters (trimmed, counted as
    /// grapheme clusters). The one definition: the reply draft and the repositories both use it.
    public static let googlePlayReplyLimit = 350
}

/// The platform filter in the top bar and on cards.
public enum StoreFilter: Hashable, Sendable {
    case all
    case only(Store)

    /// Label used in the top bar.
    public var topBarLabel: String {
        switch self {
        case .all: "All platforms"
        case let .only(store): store.displayName
        }
    }

    /// Label used on a card.
    public var cardLabel: String {
        switch self {
        case .all: "All"
        case let .only(store): store.displayName
        }
    }
}

public enum DateRangePreset: String, CaseIterable, Hashable, Sendable {
    case last7Days
    case last30Days
    case thisMonth

    public var label: String {
        switch self {
        case .last7Days: "7D"
        case .last30Days: "30D"
        case .thisMonth: "This month"
        }
    }

    /// The name used over MCP and in stored data.
    public var argumentName: String {
        switch self {
        case .last7Days: "7D"
        case .last30Days: "30D"
        case .thisMonth: "thisMonth"
        }
    }
}

public struct AppID: Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

/// Severity of a status. Colour is never the only signal; see `symbolName`.
public enum StatusLevel: Hashable, Sendable {
    // swiftlint:disable:next identifier_name
    case ok
    case warning
    case problem
    case inactive

    /// SF Symbols name, a distinct shape per level.
    public var symbolName: String {
        switch self {
        case .ok: "circle.fill"
        case .warning: "triangle.fill"
        case .problem: "square.fill"
        case .inactive: "circle"
        }
    }

    /// Higher is more severe: problem > warning > ok > inactive.
    var severity: Int {
        switch self {
        case .problem: 3
        case .warning: 2
        case .ok: 1
        case .inactive: 0
        }
    }
}

public enum ReleaseStatus: Hashable, Codable, Sendable {
    case live
    case waitingForReview
    case inReview
    case rejected
    case draft

    public var label: String {
        switch self {
        case .live: "Live"
        case .waitingForReview: "Waiting for review"
        case .inReview: "In review"
        case .rejected: "Rejected"
        case .draft: "Draft"
        }
    }

    public var level: StatusLevel {
        switch self {
        case .live: .ok
        case .waitingForReview, .inReview: .warning
        case .rejected: .problem
        case .draft: .inactive
        }
    }

    var phrase: String {
        switch self {
        case .live: "is live"
        case .waitingForReview: "is waiting for review"
        case .inReview: "is in review"
        case .rejected: "was rejected"
        case .draft: "is a draft"
        }
    }
}

public struct StoreListing: Hashable, Codable, Sendable {
    public let store: Store
    public let version: String
    public let status: ReleaseStatus

    public init(store: Store, version: String, status: ReleaseStatus) {
        self.store = store
        self.version = version
        self.status = status
    }
}
