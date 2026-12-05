import Foundation
import HTTPTypes
import Hummingbird

/// The small pages the browser shows while a client signs in. Self-contained: no script, no image, nothing
/// loaded from anywhere, and no text taken from the request except the sign-in's own id in the wait address.
enum OAuthPages {
    static let waitPath = "/authorize/wait"

    /// "Approve this in Duostore", then the browser asks for the outcome. The wait request is held until
    /// the person answers or a while passes; meanwhile the browser keeps showing this page.
    static func waiting(_ requestID: String) -> Response {
        let target = "\(waitPath)?request=\(requestID)"
        return page(
            200,
            title: "Approve this in Duostore",
            text: "Duostore asks whether to allow this client. Answer in the Duostore window. This page continues "
                + "when you have decided.",
            refresh: target
        )
    }

    /// A refusal. It never sends the browser anywhere.
    static func refused(_ text: String, status: Int = 400) -> Response {
        page(status, title: "Duostore could not start this sign-in", text: text, refresh: nil)
    }

    static let unknownClient = "This client is not registered with Duostore, or its registration has expired. "
        + "Remove the Duostore server in your client and add it again."
    static let redirectMismatch = "The return address does not match one this client registered, or is not an "
        + "address on this Mac."
    static let busy = "Another sign-in is waiting in Duostore. Answer it there first, then try again."
    static let badRequest = "The sign-in request is incomplete or not supported. Duostore needs the "
        + "authorization code flow with an S256 code challenge, for the address of this server."
    static let unknownWait = "This sign-in has ended. Start it again from your client."

    private static func page(_ status: Int, title: String, text: String, refresh: String?) -> Response {
        let meta = refresh.map { #"<meta http-equiv="refresh" content="0;url=\#($0)">"# } ?? ""
        let html = """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8">\(meta)<title>\(title)</title>
        <style>body{font:15px -apple-system,sans-serif;background:#111;color:#eee;margin:15vh auto;max-width:32em;\
        padding:0 1em}h1{font-size:20px}</style></head>
        <body><h1>\(title)</h1><p>\(text)</p></body></html>
        """
        let headers: HTTPFields = [
            .contentType: "text/html; charset=utf-8",
            .cacheControl: "no-store",
            .contentSecurityPolicy: "default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'none'",
            HTTPField.Name("Referrer-Policy")!: "no-referrer"
        ]
        return Response(
            status: .init(code: status), headers: headers, body: .init(byteBuffer: ByteBuffer(string: html))
        )
    }
}
