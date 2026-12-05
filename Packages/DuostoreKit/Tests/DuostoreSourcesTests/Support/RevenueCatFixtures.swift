@testable import DuostoreSources
import Foundation

/// Hand-written RevenueCat REST API v2 bodies in the documented layout, with invented ids and values.
enum RevenueCatFixtures {
    /// Invented, shorter than any real key, and put together here so no scanner reads it as one.
    static let key = ["sk", "INVENTEDKEY01"].joined(separator: "_")
    static let project = "proj1a2b3c4d"
    static let projectName = "Sample Project"
    static let projectsPath = "/v2/projects"
    /// 2026-12-01T09:30:00Z in milliseconds.
    static let updatedMillis: Int64 = 1_796_117_400_000

    static func overviewPath(_ project: String = project) -> String {
        "/v2/projects/\(project)/metrics/overview"
    }

    static func fields(key: String = key, project: String? = nil) -> [String: String] {
        var fields = ["apiKey": key]
        fields["projectID"] = project
        return fields
    }

    static func secret(project: String? = nil) throws -> Data {
        try RevenueCatConnector.secret(from: fields(project: project))
    }

    struct Metric {
        let id: String
        let name: String
        let value: Double
        let period: String
    }

    static let metrics = [
        Metric(id: "active_trials", name: "Active Trials", value: 12, period: "P0D"),
        Metric(id: "active_subscriptions", name: "Active Subscriptions", value: 340, period: "P0D"),
        Metric(id: "mrr", name: "MRR", value: 1250, period: "P0D"),
        Metric(id: "revenue", name: "Revenue", value: 4000, period: "P28D"),
        Metric(id: "new_customers", name: "New Customers", value: 900, period: "P28D")
    ]

    static func data(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    static func projects(_ ids: [String] = [project], next: String? = nil) -> Data {
        data([
            "object": "list",
            "items": ids.map { ["object": "project", "id": $0, "name": projectName, "created_at": 1_700_000_000_000] },
            "next_page": next ?? NSNull(),
            "url": "/v2/projects"
        ] as [String: Any])
    }

    static func overview(_ metrics: [Metric] = metrics, currency: String = "USD") -> Data {
        data([
            "object": "overview_metrics",
            "currency": currency,
            "metrics": metrics.map { metric in
                [
                    "object": "overview_metric", "id": metric.id, "name": metric.name,
                    "description": "Invented description", "unit": "#", "period": metric.period,
                    "value": metric.value, "last_updated_at": updatedMillis,
                    "last_updated_at_iso8601": "2026-12-01T09:30:00Z"
                ] as [String: Any]
            }
        ] as [String: Any])
    }

    /// One whole read without a project id: the project list, then the overview.
    static func scriptSync(_ transport: ScriptedTransport, _ metrics: [Metric] = metrics) {
        transport.enqueue(path: projectsPath, body: projects())
        transport.enqueue(path: overviewPath(), body: overview(metrics))
    }
}
