import Foundation

/// One review as the client returns it: the reviewer's comment and the developer's reply, if any.
public struct GooglePlayReview: Equatable, Sendable {
    public let id: String
    public let author: String
    public let stars: Int
    /// Older reviews can have a title; Google sends it before the body, separated by a tab.
    public let title: String?
    public let text: String
    /// When the reviewer last changed the review.
    public let date: Date
    /// The reviewer's device language code, such as "en" or "pt_BR"; not always the language of the text.
    public let language: String?
    public let version: String?
    public let reply: GooglePlayReply?
}

public struct GooglePlayReply: Equatable, Sendable {
    public let text: String
    public let date: Date
}

// MARK: - Wire format of `reviews.list`

struct GPReviewsPage: Decodable {
    let reviews: [GPReview]?
    let tokenPagination: GPTokenPagination?
}

struct GPTokenPagination: Decodable {
    let nextPageToken: String?
}

struct GPReview: Decodable {
    let reviewId: String?
    let authorName: String?
    let comments: [GPComment]?
}

/// Holds either a user comment or a developer comment.
struct GPComment: Decodable {
    let userComment: GPUserComment?
    let developerComment: GPDeveloperComment?
}

struct GPUserComment: Decodable {
    let text: String?
    let lastModified: GPTimestamp?
    let starRating: Int?
    let reviewerLanguage: String?
    let appVersionName: String?
}

struct GPDeveloperComment: Decodable {
    let text: String?
    let lastModified: GPTimestamp?
}

/// `seconds` is an int64 sent as a JSON string; a plain number is accepted too. Anything else gives no
/// date rather than failing the page, so the review that needs it decides what that costs.
struct GPTimestamp: Decodable {
    let date: Date?

    private enum CodingKeys: String, CodingKey {
        case seconds
    }

    init(from decoder: any Decoder) throws {
        let container = try? decoder.container(keyedBy: CodingKeys.self)
        let seconds: Int64? = if let text = try? container?.decode(String.self, forKey: .seconds) {
            Int64(text)
        } else {
            try? container?.decode(Int64.self, forKey: .seconds)
        }
        date = seconds.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }
}

struct GPReplyRequest: Encodable {
    let replyText: String
}
