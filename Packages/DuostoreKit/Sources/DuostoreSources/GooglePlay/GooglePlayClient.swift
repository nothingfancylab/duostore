import Foundation

/// Client for the Google Play Developer API's reviews: a list, and one write (a reply). It maps HTTP statuses
/// and decoding failures to `SourceError`; transport failures are already mapped by the transport. No
/// response body reaches an error or a log.
public struct GooglePlayClient: Sendable {
    /// Following `nextPageToken` past this many pages is a failure, so a looping server cannot hold a sync.
    private static let maxPages = 20
    /// The largest page Google serves.
    static let pageSize = 100

    private let tokens: GooglePlayTokenSource
    private let transport: any HTTPTransport
    let baseURL: URL

    public init(
        tokens: GooglePlayTokenSource,
        transport: any HTTPTransport,
        // swiftlint:disable:next force_unwrapping
        baseURL: URL = URL(string: "https://androidpublisher.googleapis.com")!
    ) {
        self.tokens = tokens
        self.transport = transport
        self.baseURL = baseURL
    }

    /// Newest first as Google sends them, at most `max`. Google gives only reviews created or changed in the
    /// last week. Stops asking for pages once `max` reviews are in hand.
    public func reviews(packageName: String, max: Int) async throws -> [GooglePlayReview] {
        guard max > 0 else { return [] }
        var result: [GooglePlayReview] = []
        var token: String?
        var seen: Set<String> = []
        for _ in 0 ..< Self.maxPages {
            var query = [URLQueryItem(name: "maxResults", value: String(min(Self.pageSize, max)))]
            if let token {
                query.append(URLQueryItem(name: "token", value: token))
            }
            let url = try url(packageName, "/reviews", query: query)
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            let data = try await send(request)
            guard let page = try? JSONDecoder().decode(GPReviewsPage.self, from: data) else {
                throw SourceError.badResponse
            }
            for item in page.reviews ?? [] {
                try result.append(Self.review(item))
            }
            guard result.count < max, let next = page.tokenPagination?.nextPageToken, !next.isEmpty else {
                return Array(result.prefix(max))
            }
            guard seen.insert(next).inserted else { throw SourceError.badResponse }
            token = next
        }
        throw SourceError.badResponse
    }

    /// Replies to a review; Google replaces a reply that is already there. The only request that writes.
    /// It is sent once and never retried, so a reply cannot be posted twice.
    public func reply(packageName: String, reviewID: String, text: String) async throws {
        guard !reviewID.isEmpty, let id = reviewID.addingPercentEncoding(
            withAllowedCharacters: GooglePlayTokenSource.unreserved
        ) else { throw SourceError.badResponse }
        let url = try url(packageName, "/reviews/\(id):reply", query: [])
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(GPReplyRequest(replyText: text))
        _ = try await send(request)
    }

    // MARK: - Requests

    /// `path` is already percent-encoded; the package name is checked so it cannot change the path.
    private func url(_ packageName: String, _ path: String, query: [URLQueryItem]) throws -> URL {
        guard GooglePlayCredentials.isPackageName(packageName),
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false)
        else { throw SourceError.badResponse }
        components.percentEncodedPath = "/androidpublisher/v3/applications/\(packageName)\(path)"
        components.queryItems = query.isEmpty ? nil : query
        guard let url = components.url else { throw SourceError.badResponse }
        return url
    }

    /// Authorises and sends one request; a status outside 200...299 becomes a `SourceError`.
    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        try await request.setValue("Bearer \(tokens.token())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
        return try Self.checked(data, response)
    }

    /// The body of a response with a status in 200...299; any other status becomes a `SourceError`.
    static func checked(_ data: Data, _ response: HTTPURLResponse) throws -> Data {
        switch response.statusCode {
        case 200 ..< 300:
            data
        case 401:
            throw SourceError.unauthorized
        case 403:
            throw SourceError.forbidden
        case 429:
            throw SourceError.rateLimited(retryAfter: ASCClient.retryAfter(response))
        default:
            throw SourceError.http(status: response.statusCode, code: nil)
        }
    }

    // MARK: - Mapping

    /// "Title\tBody" gives both; text without a tab is the body only. An empty title is none.
    static func titleAndBody(_ text: String) -> (title: String?, body: String) {
        let parts = text.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false)
        let body = String(parts.last ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard parts.count == 2 else { return (nil, body) }
        let title = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
        return (title.isEmpty ? nil : title, body)
    }

    /// The first user comment is the review; a broken developer comment costs the review its reply only.
    private static func review(_ item: GPReview) throws -> GooglePlayReview {
        let comments = item.comments ?? []
        guard let id = item.reviewId, !id.isEmpty,
              let user = comments.lazy.compactMap(\.userComment).first,
              let stars = user.starRating, (1 ... 5).contains(stars),
              let date = user.lastModified?.date
        else { throw SourceError.badResponse }
        let reply = comments.lazy.compactMap(\.developerComment).first.flatMap { comment in
            comment.text.flatMap { text in comment.lastModified?.date.map { GooglePlayReply(text: text, date: $0) } }
        }
        let (title, text) = titleAndBody(user.text ?? "")
        return GooglePlayReview(
            id: id, author: item.authorName ?? "", stars: stars, title: title, text: text, date: date,
            language: user.reviewerLanguage.flatMap { $0.isEmpty ? nil : $0 },
            version: user.appVersionName.flatMap { $0.isEmpty ? nil : $0 }, reply: reply
        )
    }
}
