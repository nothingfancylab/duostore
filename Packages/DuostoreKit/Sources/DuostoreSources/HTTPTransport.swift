import Foundation

/// The only way app code reaches the network.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession

    /// The default session is ephemeral (no on-disk cache, cookies or credential storage) and refuses
    /// redirects, so a request header such as `Authorization` can never follow a 3xx to another host.
    /// A custom session must refuse redirects itself; this transport does not add that to it.
    public init(session: URLSession? = nil) {
        self.session = session ?? URLSession(configuration: .ephemeral, delegate: RedirectRefuser(), delegateQueue: nil)
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw SourceError.badResponse }
            return (data, http)
        } catch let error as URLError {
            if error.code == .cancelled {
                throw CancellationError()
            }
            throw SourceError(urlError: error)
        }
    }
}

/// Answers every redirect with "do not follow", so the 3xx comes back to the caller as a response.
final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _: URLSession,
        task _: URLSessionTask,
        willPerformHTTPRedirection _: HTTPURLResponse,
        newRequest _: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}
