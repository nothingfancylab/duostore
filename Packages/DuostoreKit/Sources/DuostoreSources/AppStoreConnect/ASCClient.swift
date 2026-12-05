import Foundation

/// Client for the App Store Connect API: reads, and one write (a reply to a review). It maps HTTP statuses and decoding
/// failures to
/// `SourceError`; transport failures are already mapped by the transport.
public struct ASCClient: Sendable {
    /// Following `links.next` past this many pages is a failure, so a looping server cannot hold a sync forever.
    private static let maxPages = 100

    private let signer: ASCTokenSigner
    private let transport: any HTTPTransport
    let baseURL: URL

    public init(
        signer: ASCTokenSigner,
        transport: any HTTPTransport,
        baseURL: URL = URL(string: "https://api.appstoreconnect.apple.com")! // swiftlint:disable:this force_unwrapping
    ) {
        self.signer = signer
        self.transport = transport
        self.baseURL = baseURL
    }

    public func apps() async throws -> [ASCApp] {
        var result: [ASCApp] = []
        try await forEachPage(AppAttributes.self, from: listURL("/v1/apps")) { page in
            for item in page.data {
                guard let name = item.attributes?.name, let bundle = item.attributes?.bundleId else {
                    throw SourceError.badResponse
                }
                result.append(ASCApp(id: item.id, name: name, bundleID: bundle, sku: item.attributes?.sku))
            }
            return true
        }
        return result
    }

    public func versions(appID: String) async throws -> [ASCVersion] {
        try Self.validate(appID: appID)
        var result: [ASCVersion] = []
        try await forEachPage(VersionAttributes.self, from: listURL("/v1/apps/\(appID)/appStoreVersions")) { page in
            for item in page.data {
                guard let attributes = item.attributes,
                      let versionString = attributes.versionString,
                      let platform = attributes.platform,
                      let state = attributes.appVersionState,
                      let created = ASCDates.parse(attributes.createdDate)
                else { throw SourceError.badResponse }
                result.append(ASCVersion(
                    id: item.id, versionString: versionString, platform: platform, state: state, createdDate: created
                ))
            }
            return true
        }
        return result
    }

    /// Newest first, at most `max`. Stops requesting pages once `max` reviews are in hand.
    public func reviews(appID: String, max: Int) async throws -> [ASCReview] {
        try Self.validate(appID: appID)
        guard max > 0 else { return [] }
        var result: [ASCReview] = []
        let url = try listURL(
            "/v1/apps/\(appID)/customerReviews",
            extra: [URLQueryItem(name: "sort", value: "-createdDate"), URLQueryItem(name: "include", value: "response")]
        )
        try await forEachPage(ReviewAttributes.self, from: url) { page in
            let responses = Self.responses(in: page.included ?? [])
            for item in page.data {
                try result.append(Self.review(item, responses: responses))
            }
            return result.count < max
        }
        return Array(result.prefix(max))
    }

    /// Creates your response to a review; a response that is already there is replaced. The only
    /// request that writes. It is sent once and never retried, so a reply cannot be posted twice.
    public func respond(toReview reviewID: String, text: String) async throws {
        guard !reviewID.isEmpty, var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        components.path = "/v1/customerReviewResponses"
        guard let url = components.url,
              let body = try? JSONEncoder().encode(ASCResponseCreate(reviewID: reviewID, text: text))
        else { throw SourceError.badResponse }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        _ = try await send(request)
    }

    // MARK: - Paging and requests

    /// App ids are numeric; anything else could change the request path.
    private static func validate(appID: String) throws {
        guard !appID.isEmpty, appID.utf8.allSatisfy({ (0x30 ... 0x39).contains($0) }) else {
            throw SourceError.badResponse
        }
    }

    private func listURL(_ path: String, extra: [URLQueryItem] = []) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        components.path = path
        components.queryItems = extra + [URLQueryItem(name: "limit", value: "200")]
        guard let url = components.url else { throw SourceError.badResponse }
        return url
    }

    /// A `links.next` is followed (and signed) only when it stays on the API's own origin over https.
    private func acceptedNext(_ text: String) throws -> URL {
        guard let url = URL(string: text),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              host == baseURL.host?.lowercased(),
              url.port == baseURL.port
        else { throw SourceError.badResponse }
        return url
    }

    /// Calls `body` for each page; `body` returns whether to continue to `links.next`.
    /// A repeated URL, an off-origin `next`, or a `next` after the page cap all throw `.badResponse`.
    private func forEachPage<Attributes: Decodable & Sendable>(
        _: Attributes.Type,
        from first: URL,
        _ body: (ASCPage<Attributes>) throws -> Bool
    ) async throws {
        var visited: Set<URL> = [first]
        var current = first
        for _ in 0 ..< Self.maxPages {
            let page: ASCPage<Attributes> = try await get(current)
            guard try body(page), let text = page.links?.next else { return }
            let url = try acceptedNext(text)
            guard visited.insert(url).inserted else { throw SourceError.badResponse }
            current = url
        }
        throw SourceError.badResponse
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        let data = try await send(request)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw SourceError.badResponse
        }
    }

    /// Signs and sends one request; a status outside 200...299 becomes a `SourceError`. A request
    /// that sets its own `Accept` keeps it; any other asks for JSON.
    func send(_ request: URLRequest) async throws -> Data {
        var request = request
        try await request.setValue("Bearer \(signer.token())", forHTTPHeaderField: "Authorization")
        if request.value(forHTTPHeaderField: "Accept") == nil {
            request.setValue("application/json", forHTTPHeaderField: "Accept")
        }
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200 ..< 300:
            return data
        case 401:
            throw SourceError.unauthorized
        case 403:
            throw SourceError.forbidden
        case 429:
            throw SourceError.rateLimited(retryAfter: Self.retryAfter(response))
        default:
            let code = (try? JSONDecoder().decode(ASCErrorBody.self, from: data))?.errors?.first?.code
            throw SourceError.http(status: response.statusCode, code: code)
        }
    }

    /// Longest wait a `Retry-After` may ask for; anything longer is treated as not given.
    private static let maxRetryAfter: TimeInterval = 24 * 60 * 60

    /// `Retry-After` as whole seconds. A date, a negative number or an absurd wait gives nil.
    private static func retryAfter(_ response: HTTPURLResponse) -> TimeInterval? {
        guard let text = response.value(forHTTPHeaderField: "Retry-After"),
              let seconds = Int(text.trimmingCharacters(in: .whitespaces)),
              seconds >= 0, TimeInterval(seconds) <= maxRetryAfter
        else { return nil }
        return TimeInterval(seconds)
    }

    // MARK: - Review mapping

    private static func responses(in included: [IncludedResource]) -> [String: ASCReviewResponse] {
        var result: [String: ASCReviewResponse] = [:]
        for item in included where item.type == "customerReviewResponses" {
            // A broken response object costs that review its reply, not the whole page.
            guard let attributes = item.attributes,
                  let body = attributes.responseBody,
                  let modified = ASCDates.parse(attributes.lastModifiedDate)
            else { continue }
            result[item.id] = ASCReviewResponse(
                id: item.id, body: body, lastModified: modified, isPublished: attributes.state == "PUBLISHED"
            )
        }
        return result
    }

    private static func review(
        _ item: ASCPage<ReviewAttributes>.Resource,
        responses: [String: ASCReviewResponse]
    ) throws -> ASCReview {
        guard let attributes = item.attributes,
              let rating = attributes.rating,
              let created = ASCDates.parse(attributes.createdDate)
        else { throw SourceError.badResponse }
        let reference = item.relationships?.response?.data
        return ASCReview(
            id: item.id,
            rating: rating,
            title: attributes.title,
            body: attributes.body ?? "",
            nickname: attributes.reviewerNickname ?? "",
            createdDate: created,
            territory: attributes.territory ?? "",
            response: reference.flatMap { responses[$0.id] }
        )
    }
}
