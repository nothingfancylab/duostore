import DuostoreCore
import Foundation

/// Where the browser lands after the person signs in with Google. One redirect decides the sign-in.
protocol RedirectReceiver: Sendable {
    /// "http://127.0.0.1:<port>", as given to Google.
    var redirectURI: String { get }
    /// Waits for the one redirect: the authorization code, or a `SourceFailure` with a fixed sentence. Times
    /// out; cancelling the task stops it. Listening ends either way.
    func code() async throws -> String
    /// Stops listening; a waiting `code()` throws `CancellationError`.
    func stop()
}

/// What one request that reached the loopback receiver means. Nothing from it is logged or shown.
enum RedirectRequest {
    enum Outcome: Equatable {
        /// Not the redirect (another path, no query, another host, a favicon): answered 404, still waiting.
        case ignore
        case code(String)
        case failure(SourceFailure)
    }

    static let wrongState = SourceFailure("The answer from Google did not belong to this sign-in. Try again.")
    static let denied = SourceFailure("The sign-in was cancelled in the browser. Choose Sign In with Google… to try "
        + "again.")
    static let notFinished = SourceFailure("Google did not finish the sign-in. Try again.")
    static let timedOut = SourceFailure("The sign-in took longer than 5 minutes. Choose Sign In with Google… to try "
        + "again.")

    /// The page every decided request gets.
    static let page = "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><title>Duostore</title></head>"
        + "<body style=\"font-family: -apple-system, sans-serif; margin: 3em;\">"
        + "<p>You can close this window and return to Duostore.</p></body></html>"

    /// Decides one request from its head (request line and headers). Only a GET of `/` with a query, sent to
    /// this receiver's own host, can decide: a code with the matching state, or a failure.
    static func outcome(_ head: String, state: String, port: UInt16) -> Outcome {
        let lines = head.components(separatedBy: "\r\n")
        let parts = (lines.first ?? "").split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "GET", isOwnHost(lines.dropFirst(), port: port),
              let target = URLComponents(string: String(parts[1])), target.path == "/",
              let items = target.queryItems, !items.isEmpty
        else { return .ignore }
        let query = Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard query["state"] != nil || query["code"] != nil || query["error"] != nil else { return .ignore }
        guard query["state"] == state else { return .failure(wrongState) }
        if let error = query["error"] {
            return .failure(error == "access_denied" ? denied : notFinished)
        }
        guard let code = query["code"], !code.isEmpty, code.utf8.count <= 4096 else { return .failure(notFinished) }
        return .code(code)
    }

    /// The `Host` header names this receiver, as the MCP server checks its own (`RequestAdapter.isAllowedHost`).
    private static func isOwnHost(_ headers: ArraySlice<String>, port: UInt16) -> Bool {
        let hosts = headers.compactMap { line -> String? in
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "host"
            else { return nil }
            return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces).lowercased()
        }
        return hosts.count == 1 && (hosts[0] == "127.0.0.1:\(port)" || hosts[0] == "localhost:\(port)")
    }

    /// The bytes sent back: the fixed page for a decided request, a bare 404 for an ignored one.
    static func response(for outcome: Outcome) -> Data {
        let (status, body, type) = outcome == .ignore
            ? ("404 Not Found", "", "text/plain")
            : ("200 OK", page, "text/html; charset=utf-8")
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.utf8.count)\r\n"
            + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\nConnection: close\r\n\r\n"
        return Data((head + body).utf8)
    }
}

/// The one result of a sign-in wait: the first `finish` wins, later ones change nothing. `wait` ends with
/// it, after `timeout`, or when its task is cancelled.
final class OneShot: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<String, any Error>?
    private var waiter: CheckedContinuation<String, any Error>?

    /// True when this call decided the result.
    @discardableResult
    func finish(_ outcome: Result<String, any Error>) -> Bool {
        let (decided, resumed): (Bool, CheckedContinuation<String, any Error>?) = lock.withLock {
            guard result == nil else { return (false, nil) }
            result = outcome
            defer { waiter = nil }
            return (true, waiter)
        }
        resumed?.resume(with: outcome)
        return decided
    }

    var isFinished: Bool {
        lock.withLock { result != nil }
    }

    func wait(
        timeout: Duration, sleep: @escaping @Sendable (Duration) async throws -> Void
    ) async throws -> String {
        let timer = Task { [weak self] in
            do {
                try await sleep(timeout)
            } catch {
                return
            }
            self?.finish(.failure(RedirectRequest.timedOut))
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let ready: Result<String, any Error>? = lock.withLock {
                    if let result {
                        return result
                    }
                    waiter = continuation
                    return nil
                }
                if let ready {
                    continuation.resume(with: ready)
                }
            }
        } onCancel: {
            finish(.failure(CancellationError()))
        }
    }
}
