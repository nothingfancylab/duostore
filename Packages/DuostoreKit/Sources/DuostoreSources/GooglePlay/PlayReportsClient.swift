import Foundation

/// One file in the developer's report bucket: its full object name and its size in bytes.
struct PlayReportObject: Equatable, Sendable {
    let name: String
    let size: Int
    /// Changes whenever the file's content does; nil when Google gives none.
    var generation: String?
}

/// Reads Google Play's report files from the developer's Cloud Storage bucket with the Cloud Storage JSON API:
/// lists objects by prefix and downloads one. Play Console lets the service account read the money files
/// once it has "View financial data", and the statistics files once it has "View app information" for all apps; the
/// token carries the `devstorage.read_only` scope. Nothing here writes. No response body reaches an error or a log.
struct PlayReportsClient: Sendable {
    /// Following `nextPageToken` past this many pages is a failure, so a looping server cannot hold a sync.
    private static let maxPages = 20

    private let tokens: GooglePlayTokenSource
    private let transport: any HTTPTransport
    private let bucket: String
    private let baseURL: URL

    init(
        tokens: GooglePlayTokenSource, transport: any HTTPTransport, bucket: String,
        // swiftlint:disable:next force_unwrapping
        baseURL: URL = URL(string: "https://storage.googleapis.com")!
    ) {
        self.tokens = tokens
        self.transport = transport
        self.bucket = bucket
        self.baseURL = baseURL
    }

    /// Every object whose name starts with `prefix`, in the order Google lists them (by name).
    func objects(prefix: String) async throws -> [PlayReportObject] {
        var result: [PlayReportObject] = []
        var token: String?
        for _ in 0 ..< Self.maxPages {
            var query = [URLQueryItem(name: "prefix", value: prefix), URLQueryItem(name: "maxResults", value: "1000")]
            if let token {
                query.append(URLQueryItem(name: "pageToken", value: token))
            }
            let data = try await send(url(object: nil, query: query))
            guard let page = try? JSONDecoder().decode(ListPage.self, from: data) else {
                throw SourceError.badResponse
            }
            for item in page.items ?? [] {
                guard let size = Int(item.size), size >= 0 else { throw SourceError.badResponse }
                result.append(PlayReportObject(name: item.name, size: size, generation: item.generation))
            }
            guard let next = page.nextPageToken, !next.isEmpty, next != token else { return result }
            token = next
        }
        throw SourceError.badResponse
    }

    /// The object's bytes. One larger than `maxBytes`, by its listed size or by what arrives, is refused.
    func download(_ object: PlayReportObject, maxBytes: Int) async throws -> Data {
        guard object.size <= maxBytes else { throw SourceError.badResponse }
        let data = try await send(url(object: object.name, query: [URLQueryItem(name: "alt", value: "media")]))
        guard data.count <= maxBytes else { throw SourceError.badResponse }
        return data
    }

    // MARK: - Requests

    /// The bucket's object list, or one object, with the object name encoded as one path segment.
    private func url(object: String?, query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw SourceError.badResponse
        }
        var path = "/storage/v1/b/\(bucket)/o"
        if let object {
            guard let encoded = object.addingPercentEncoding(withAllowedCharacters: GooglePlayTokenSource.unreserved)
            else { throw SourceError.badResponse }
            path += "/\(encoded)"
        }
        components.percentEncodedPath = path
        components.queryItems = query
        guard let url = components.url else { throw SourceError.badResponse }
        return url
    }

    private func send(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        try await request.setValue("Bearer \(tokens.token())", forHTTPHeaderField: "Authorization")
        let (data, response) = try await transport.send(request)
        return try GooglePlayClient.checked(data, response)
    }

    private struct ListPage: Decodable {
        let items: [ListItem]?
        let nextPageToken: String?
    }

    /// Google sends sizes and generations as decimal strings.
    private struct ListItem: Decodable {
        let name: String
        let size: String
        let generation: String?
    }
}
