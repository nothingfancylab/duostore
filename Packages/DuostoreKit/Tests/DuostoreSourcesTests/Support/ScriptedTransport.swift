@testable import DuostoreSources
import Foundation

/// A transport that never touches the network. Responses are queued per path and query; a request with
/// no matching script is recorded and answered with status 599, so an unexpected request cannot go unnoticed.
final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    struct Script {
        let path: String
        let query: [String: String]
        let status: Int
        let headers: [String: String]
        let body: Data
    }

    static let unscriptedStatus = 599

    private let lock = NSLock()
    private var scripts: [Script] = []
    private var seen: [URLRequest] = []
    private var unscripted: [URLRequest] = []

    /// Queues a response for the first unused script whose path equals the request path and whose
    /// `query` items all appear in the request.
    func enqueue(
        path: String,
        query: [String: String] = [:],
        status: Int = 200,
        headers: [String: String] = [:],
        body: Data
    ) {
        lock.withLock {
            scripts.append(Script(path: path, query: query, status: status, headers: headers, body: body))
        }
    }

    var requests: [URLRequest] {
        lock.withLock { seen }
    }

    /// Requests that had no script.
    var unscriptedRequests: [URLRequest] {
        lock.withLock { unscripted }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        let match: Script? = lock.withLock {
            seen.append(request)
            guard let index = scripts.firstIndex(where: { script in
                script.path == url.path && script.query.allSatisfy { query[$0.key] == $0.value }
            }) else {
                unscripted.append(request)
                return nil
            }
            return scripts.remove(at: index)
        }
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: match?.status ?? Self.unscriptedStatus,
            httpVersion: "HTTP/1.1",
            headerFields: match?.headers ?? [:]
        ) else { throw URLError(.badServerResponse) }
        return (match?.body ?? Data(), response)
    }
}
