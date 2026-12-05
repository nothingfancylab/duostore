import Foundation

public struct ASCApp: Equatable, Sendable {
    public let id: String
    public let name: String
    public let bundleID: String
    /// The app's SKU; an in-app purchase row in a sales report names it as its parent.
    public let sku: String?

    public init(id: String, name: String, bundleID: String, sku: String? = nil) {
        self.id = id
        self.name = name
        self.bundleID = bundleID
        self.sku = sku
    }
}

public struct ASCVersion: Equatable, Sendable {
    public let id: String
    public let versionString: String
    public let platform: String
    /// The raw `appVersionState` value.
    public let state: String
    public let createdDate: Date

    public init(id: String, versionString: String, platform: String, state: String, createdDate: Date) {
        self.id = id
        self.versionString = versionString
        self.platform = platform
        self.state = state
        self.createdDate = createdDate
    }
}

public struct ASCReview: Equatable, Sendable {
    public let id: String
    public let rating: Int
    public let title: String?
    public let body: String
    public let nickname: String
    public let createdDate: Date
    /// Three-letter territory code.
    public let territory: String
    public let response: ASCReviewResponse?

    public init(
        id: String, rating: Int, title: String?, body: String, nickname: String,
        createdDate: Date, territory: String, response: ASCReviewResponse?
    ) {
        self.id = id
        self.rating = rating
        self.title = title
        self.body = body
        self.nickname = nickname
        self.createdDate = createdDate
        self.territory = territory
        self.response = response
    }
}

public struct ASCReviewResponse: Equatable, Sendable {
    public let id: String
    public let body: String
    public let lastModified: Date
    public let isPublished: Bool

    public init(id: String, body: String, lastModified: Date, isPublished: Bool) {
        self.id = id
        self.body = body
        self.lastModified = lastModified
        self.isPublished = isPublished
    }
}

// MARK: - Wire format (JSON:API)

/// One page of a list response. `data` is required, so a body such as `{}` fails to decode.
struct ASCPage<Attributes: Decodable & Sendable>: Decodable, Sendable {
    struct Resource: Decodable, Sendable {
        let type: String
        let id: String
        let attributes: Attributes?
        let relationships: Relationships?
    }

    struct Relationships: Decodable, Sendable {
        let response: ToOne?
    }

    struct ToOne: Decodable, Sendable {
        let data: Reference?
    }

    struct Reference: Decodable, Sendable {
        let type: String
        let id: String
    }

    struct Links: Decodable, Sendable {
        let next: String?
    }

    let data: [Resource]
    let included: [IncludedResource]?
    let links: Links?
}

struct IncludedResource: Decodable, Sendable {
    let type: String
    let id: String
    let attributes: ResponseAttributes?
}

struct AppAttributes: Decodable, Sendable {
    let name: String?
    let bundleId: String?
    let sku: String?
}

struct VersionAttributes: Decodable, Sendable {
    let versionString: String?
    let platform: String?
    let appVersionState: String?
    let createdDate: String?
}

struct ReviewAttributes: Decodable, Sendable {
    let rating: Int?
    let title: String?
    let body: String?
    let reviewerNickname: String?
    let createdDate: String?
    let territory: String?
}

struct ResponseAttributes: Decodable, Sendable {
    let responseBody: String?
    let lastModifiedDate: String?
    let state: String?
}

/// The body of the request that creates or replaces the response to a review.
struct ASCResponseCreate: Encodable, Sendable {
    struct Payload: Encodable, Sendable {
        let type = "customerReviewResponses"
        let attributes: ASCResponseAttributes
        let relationships: ASCResponseRelationships
    }

    let data: Payload

    init(reviewID: String, text: String) {
        data = Payload(
            attributes: ASCResponseAttributes(responseBody: text),
            relationships: ASCResponseRelationships(review: ASCReviewLink(data: ASCReviewReference(id: reviewID)))
        )
    }
}

struct ASCResponseAttributes: Encodable, Sendable {
    let responseBody: String
}

struct ASCResponseRelationships: Encodable, Sendable {
    let review: ASCReviewLink
}

struct ASCReviewLink: Encodable, Sendable {
    let data: ASCReviewReference
}

struct ASCReviewReference: Encodable, Sendable {
    let type = "customerReviews"
    let id: String
}

struct ASCErrorBody: Decodable, Sendable {
    struct Entry: Decodable, Sendable {
        let code: String?
    }

    let errors: [Entry]?
}

enum ASCDates {
    private static let plain = Date.ISO8601FormatStyle()
    private static let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)

    /// ISO 8601 with or without fractional seconds. `nil` when the text is neither.
    static func parse(_ text: String?) -> Date? {
        guard let text else { return nil }
        return (try? Date(text, strategy: plain)) ?? (try? Date(text, strategy: fractional))
    }
}
