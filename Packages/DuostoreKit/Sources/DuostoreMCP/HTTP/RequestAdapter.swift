import Foundation
import HTTPTypes
import Hummingbird
import MCP

/// Checks that need no state, and the conversions between Hummingbird's types and the SDK's.
enum RequestAdapter {
    static let maxBodyBytes = 1_000_000
    static let maxAuthorizationBytes = 256

    /// The token of a well-formed `Authorization: Bearer <token>` header; nil for anything else.
    /// The header is never logged or echoed.
    static func bearerToken(in headers: HTTPFields) -> String? {
        guard let value = headers[.authorization], value.utf8.count <= maxAuthorizationBytes else { return nil }
        let scheme = "Bearer "
        guard value.count > scheme.count, value.prefix(scheme.count).lowercased() == scheme.lowercased() else {
            return nil
        }
        let token = String(value.dropFirst(scheme.count))
        return token.contains(where: \.isWhitespace) ? nil : token
    }

    /// Only the loopback names with the port the server is bound to. The bracketed IPv6 form is
    /// refused because the server does not listen on `::1`.
    static func isAllowedHost(_ authority: String?, port: Int) -> Bool {
        guard let authority else { return false }
        let host = authority.lowercased()
        return host == "127.0.0.1:\(port)" || host == "localhost:\(port)"
    }

    /// A request from a web page carries an `Origin`; only the server's own loopback origins pass.
    static func isAllowedOrigin(_ origin: String?, port: Int) -> Bool {
        guard let origin else { return true }
        let value = origin.lowercased()
        return value == "http://127.0.0.1:\(port)" || value == "http://localhost:\(port)"
    }

    /// The `Host` comes from the request authority: Hummingbird moves it out of the header fields, and
    /// the SDK's DNS-rebinding guard accepts a request that has none. The bearer token is not passed on.
    static func sdkRequest(from request: Request, body: Data) -> MCP.HTTPRequest {
        var headers: [String: String] = [:]
        for field in request.headers where field.name != .authorization {
            headers[field.name.rawName] = field.value
        }
        if let authority = request.head.authority {
            headers["Host"] = authority
        }
        return MCP.HTTPRequest(method: "POST", headers: headers, body: body, path: "/mcp")
    }

    static func response(from sdk: MCP.HTTPResponse) -> Response {
        var headers = HTTPFields()
        for (name, value) in sdk.headers {
            if let field = HTTPField.Name(name) {
                headers[field] = value
            }
        }
        guard let body = sdk.bodyData else {
            return Response(status: .init(code: sdk.statusCode), headers: headers)
        }
        return Response(
            status: .init(code: sdk.statusCode),
            headers: headers,
            body: .init(byteBuffer: ByteBuffer(data: body))
        )
    }

    static func plain(_ code: Int, _ headers: HTTPFields = .init()) -> Response {
        Response(status: .init(code: code), headers: headers)
    }

    /// A JSON body. `noStore` adds the headers a token response must carry.
    static func json(_ code: Int, _ value: JSONValue, noStore: Bool = false) -> Response {
        var headers: HTTPFields = [.contentType: "application/json"]
        if noStore {
            headers[.cacheControl] = "no-store"
        }
        return Response(
            status: .init(code: code), headers: headers,
            body: .init(byteBuffer: ByteBuffer(string: value.encodedString()))
        )
    }

    /// The fields of a query or an `application/x-www-form-urlencoded` body (`+` is a space). Nil when a
    /// name repeats or a part does not decode, since OAuth parameters may appear once only.
    static func formFields(_ text: String) -> [String: String]? {
        var fields: [String: String] = [:]
        for part in text.split(separator: "&", omittingEmptySubsequences: true) {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let decode = { (raw: Substring) in raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding }
            guard let name = decode(pair[0]), let value = decode(pair.count > 1 ? pair[1] : ""),
                  fields.updateValue(value, forKey: name) == nil else { return nil }
        }
        return fields
    }
}
