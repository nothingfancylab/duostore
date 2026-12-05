import Foundation

/// Failures from a store connection. Cases carry no response text, title or detail.
public enum SourceError: Error, Equatable, Sendable {
    /// The pasted text is not a P-256 private key.
    case invalidKey
    case unauthorized
    case forbidden
    /// `retryAfter` is the server's `Retry-After` in seconds, when it sent one.
    case rateLimited(retryAfter: TimeInterval?)
    /// `code` is Apple's `errors[0].code` only.
    case http(status: Int, code: String?)
    /// Not connected, timed out, host not found or connection lost.
    case offline
    /// The body did not decode.
    case badResponse
    /// Any other `URLError`, reduced to its raw code so the failing URL can never reach a log or the UI.
    case transport(code: Int)
}

extension SourceError {
    init(urlError: URLError) {
        switch urlError.code {
        case .notConnectedToInternet, .timedOut, .cannotFindHost, .networkConnectionLost:
            self = .offline
        default:
            self = .transport(code: urlError.code.rawValue)
        }
    }
}
