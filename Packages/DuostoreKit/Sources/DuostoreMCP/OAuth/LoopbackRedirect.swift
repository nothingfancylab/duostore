import Foundation

/// A redirect address a client may register: plain `http` on a loopback host (`127.0.0.1`, `localhost` or
/// `[::1]`), with no user, password or fragment. Anything else is refused, so a sign-in can only ever send
/// the browser back to this Mac.
struct LoopbackRedirect: Equatable {
    static let maxLength = 512
    static let hosts: Set<String> = ["127.0.0.1", "localhost", "::1"]

    let host: String
    let port: Int?
    let path: String
    let query: String?

    init?(_ text: String) {
        guard text.utf8.count <= Self.maxLength, let parts = URLComponents(string: text),
              parts.scheme?.lowercased() == "http", parts.user == nil, parts.password == nil, parts.fragment == nil,
              let rawHost = parts.host?.lowercased() else { return nil }
        let host = rawHost.hasPrefix("[") && rawHost.hasSuffix("]") ? String(rawHost.dropFirst().dropLast()) : rawHost
        guard Self.hosts.contains(host) else { return nil }
        self.host = host
        port = parts.port
        path = parts.percentEncodedPath.isEmpty ? "/" : parts.percentEncodedPath
        query = parts.percentEncodedQuery
    }

    /// Scheme, host, path and query must match; the port may differ, since a loopback client picks a free
    /// one each time (RFC 8252, section 7.3).
    func matches(_ other: LoopbackRedirect) -> Bool {
        host == other.host && path == other.path && query == other.query
    }

    /// The address with `parameters` added to its query, every value percent-encoded.
    func url(adding parameters: [(String, String)]) -> String {
        var parts = URLComponents()
        parts.scheme = "http"
        parts.percentEncodedHost = host == "::1" ? "[::1]" : host
        parts.port = port
        parts.percentEncodedPath = path
        let added = parameters.map { "\(Self.encode($0.0))=\(Self.encode($0.1))" }
        parts.percentEncodedQuery = ([query].compactMap(\.self) + added).joined(separator: "&")
        return parts.string ?? ""
    }

    /// Only unreserved characters stay as they are; `+`, `&`, `=` and everything else are escaped.
    private static func encode(_ text: String) -> String {
        let unreserved =
            CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? ""
    }
}
