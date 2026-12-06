import Foundation
import os

/// An app's public title from its Google Play store page, since Google Play's reviews API gives none. A plain GET
/// of `https://play.google.com/store/apps/details?id=<package>&hl=en` with no header but `Accept`, carrying only the
/// public package name; the title is the page's `og:title` without " - Apps on Google Play". Best effort: any
/// failure, an answer other than 200 or a page without that title gives nil, and the package name stays.
public struct PlayStoreTitles: Sendable {
    static let host = "play.google.com"
    static let suffix = " - Apps on Google Play"
    /// Longer titles are cut; Google Play allows 30 characters.
    static let maxTitleLength = 80
    /// A store page is about 1.3 MB; anything far larger is not read.
    static let maxPageBytes = 8 * 1024 * 1024

    private let transport: any HTTPTransport
    private let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "titles")

    public init(transport: any HTTPTransport) {
        self.transport = transport
    }

    /// The app's title, or nil when it could not be read.
    public func title(of package: String) async -> String? {
        guard GooglePlayCredentials.isPackageName(package), let url = Self.url(package) else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("text/html", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await transport.send(request)
            guard response.statusCode == 200, data.count <= Self.maxPageBytes else {
                log.info("title: not read (status)")
                return nil
            }
            guard let title = Self.title(fromPage: data) else {
                log.info("title: not read (page)")
                return nil
            }
            return title
        } catch {
            // The case only: nothing from the answer reaches the log.
            log.info("title: not read (\(String(describing: type(of: error)), privacy: .public))")
            return nil
        }
    }

    static func url(_ package: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = "/store/apps/details"
        components.queryItems = [URLQueryItem(name: "id", value: package), URLQueryItem(name: "hl", value: "en")]
        return components.url
    }

    /// The `og:title` of an app's store page without the store's suffix, entities decoded, cut to
    /// `maxTitleLength`. Nil for a page without it, without the suffix (not an app page) or with an empty title.
    static func title(fromPage data: Data) -> String? {
        guard let page = String(data: data, encoding: .utf8),
              let marker = page.range(of: "property=\"og:title\""),
              let tagStart = page[..<marker.lowerBound].range(of: "<meta", options: .backwards),
              let tagEnd = page[marker.upperBound...].firstIndex(of: ">")
        else { return nil }
        let tag = page[tagStart.upperBound ..< tagEnd]
        guard let open = tag.range(of: "content=\""),
              let close = tag[open.upperBound...].firstIndex(of: "\""),
              tag[open.upperBound ..< close].hasSuffix(suffix)
        else { return nil }
        let raw = tag[open.upperBound ..< close].dropLast(suffix.count)
        let title = decodeEntities(String(raw))
            .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
        guard !title.isEmpty else { return nil }
        return String(title.prefix(maxTitleLength)).trimmingCharacters(in: .whitespaces)
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "
    ]

    /// `&amp;`, `&lt;`, `&gt;`, `&quot;`, `&apos;`, `&nbsp;` and numeric references; anything else as it is.
    static func decodeEntities(_ text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let after = rest[rest.index(after: amp)...]
            guard let semicolon = after.prefix(10).firstIndex(of: ";"),
                  let decoded = entity(String(after[..<semicolon]))
            else {
                result += "&"
                rest = after
                continue
            }
            result += decoded
            rest = after[after.index(after: semicolon)...]
        }
        return result + rest
    }

    private static func entity(_ name: String) -> String? {
        if let text = named[name] {
            return text
        }
        guard name.hasPrefix("#") else { return nil }
        let digits = name.dropFirst()
        let value = digits.first == "x" || digits.first == "X"
            ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits, radix: 10)
        guard let value, let scalar = Unicode.Scalar(value), !scalar.properties.isNoncharacterCodePoint,
              value >= 0x20 || value == 0x09
        else { return nil }
        return String(Character(scalar))
    }
}
