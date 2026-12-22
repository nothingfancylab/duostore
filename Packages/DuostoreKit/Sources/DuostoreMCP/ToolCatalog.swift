import DuostoreCore
import Foundation

/// One tool as the server lists it.
public struct ToolDescriptor: Equatable, Sendable {
    public let name: String
    public let summary: String
    public let writes: Bool
    public let defaultOn: Bool
    /// A JSON Schema object. Every tool except `read_doc` lists `docHash` as required.
    public let inputSchema: JSONValue

    /// The parameter names in the schema, in name order, without `docHash`.
    var parameters: [String] {
        guard case let .object(properties)? = inputSchema["properties"] else { return [] }
        return properties.keys.filter { $0 != "docHash" }.sorted()
    }

    public init(name: String, summary: String, writes: Bool, defaultOn: Bool, inputSchema: JSONValue) {
        self.name = name
        self.summary = summary
        self.writes = writes
        self.defaultOn = defaultOn
        self.inputSchema = inputSchema
    }
}

public enum ToolCatalog {
    /// The one tool that cannot be switched off and needs no `docHash`.
    public static let alwaysOn = "read_doc"

    /// Every tool, `read_doc` first.
    public static let all: [ToolDescriptor] = [
        tool("read_doc", "Read the index or one tool's document. Read a tool's document before calling it.",
             properties: ["topic": string("A tool name. Leave out for the index.")], gated: false),
        tool("list_sources", "List every data source with its state and last sync.", properties: [:]),
        tool("list_apps", "List the apps, the stores they are on and their release status.", properties: [:]),
        tool("get_overview", "Headline numbers and items needing attention for a range and store.",
             properties: ["range": rangeProperty, "store": storeProperty]),
        tool("get_app_metrics", "One app's funnel, release health, traffic sources and countries.",
             properties: ["appId": string("An app id from list_apps."), "range": rangeProperty, "store": storeProperty],
             required: ["appId"]),
        tool("get_source_report", "One source's own figures, never combined with another source's.",
             properties: [
                 "source": enumeration(SourceKind.allCases.map(\.rawValue), "The source, as list_sources names it."),
                 "range": rangeProperty,
                 "appId": string("Only this app, an id from list_apps."),
                 "store": storeProperty,
                 "breakdown": enumeration(ReportBreakdown.allCases.map(\.rawValue), "Also split the figures by this."),
                 "daily": boolean("Add a daily series per figure. Default false.")
             ],
             required: ["source"]),
        tool("list_reviews", "List reviews by app, store, stars and reply state, newest first, paged.",
             properties: [
                 "appId": string("Only this app."), "store": storeProperty, "stars": starsProperty,
                 "replyState": enumeration(["needsReply", "replied", "any"], "Default needsReply."),
                 "limit": integer("Page size. Default 50. Cut to 1...200."),
                 "offset": integer("Reviews to skip. Default 0. Below 0 becomes 0.")
             ]),
        tool("list_saved_replies", "List the saved reply templates.", properties: [:]),
        tool("sync_now", "Fetch fresh data from every connected source before reading. Changes nothing in any account.",
             properties: [:]),
        tool(
            "reply_to_review",
            "Send a reply to a review. Off by default; on live data it posts publicly on the store.",
            properties: ["reviewId": string("A review id from list_reviews."), "text": string("The reply text.")],
            required: ["reviewId", "text"],
            writes: true,
            defaultOn: false
        ),
        tool(
            "request_analytics_reports",
            "Turn on Apple's analytics reports for page views and traffic. Off by default; it creates a report "
                + "request in the App Store Connect account.",
            properties: [:],
            writes: true,
            defaultOn: false
        )
    ]

    // MARK: Schema building

    private static let rangeProperty = enumeration(["7D", "30D", "thisMonth"], "Default 30D.")
    private static let storeProperty = enumeration(["all", "appStore", "googlePlay"], "Default all.")
    private static let starsProperty: JSONValue = [
        "type": "array",
        "items": ["type": "integer", "minimum": 1, "maximum": 5],
        "description": "Only these star ratings."
    ]

    private static func tool(
        _ name: String,
        _ summary: String,
        properties: [String: JSONValue],
        required: [String] = [],
        writes: Bool = false,
        defaultOn: Bool = true,
        gated: Bool = true
    ) -> ToolDescriptor {
        var all = properties
        var requiredNames = required
        if gated {
            all["docHash"] = string("The docHash from read_doc(topic: \"\(name)\").")
            requiredNames.insert("docHash", at: 0)
        }
        var schema: [String: JSONValue] = ["type": "object", "properties": .object(all)]
        if !requiredNames.isEmpty {
            schema["required"] = .array(requiredNames.map { .string($0) })
        }
        return ToolDescriptor(
            name: name, summary: summary, writes: writes, defaultOn: defaultOn, inputSchema: .object(schema)
        )
    }

    private static func string(_ description: String) -> JSONValue {
        ["type": "string", "description": .string(description)]
    }

    private static func enumeration(_ values: [String], _ description: String) -> JSONValue {
        ["type": "string", "enum": .array(values.map { .string($0) }), "description": .string(description)]
    }

    private static func boolean(_ description: String) -> JSONValue {
        ["type": "boolean", "description": .string(description)]
    }

    /// No `minimum` or `maximum`: the router clamps instead of rejecting, so the schema must not promise a rejection.
    private static func integer(_ description: String) -> JSONValue {
        ["type": "integer", "description": .string(description)]
    }
}
