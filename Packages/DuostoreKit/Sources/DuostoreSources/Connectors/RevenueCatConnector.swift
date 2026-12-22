import DuostoreCore
import Foundation

/// RevenueCat: the overview metrics of one project (active subscriptions, active trials, MRR, the last 28
/// days' revenue) and the daily charts of the same four from the REST API v2. Read-only: nothing is ever written to
/// RevenueCat. RevenueCat gives these figures for the whole project, so they are not split per app or store.
public struct RevenueCatConnector: SourceConnector {
    /// A secret key is a few dozen characters; anything larger is not one.
    static let maxKeyBytes = 1024
    /// How many projects are asked for when no project id was entered: one more than the one expected.
    static let projectProbe = 2

    public static let syncNote: String? = "RevenueCat gives these figures for the whole project, not per app or store."

    public static let descriptor = SourceDescriptor(
        kind: .revenueCat,
        fields: [
            SourceField(
                id: "apiKey", label: "Secret API key",
                help: "The version 2 secret key you created in RevenueCat; it starts with sk_. Duostore reads "
                    + "with it only. It is kept in this Mac’s Keychain and never shown.",
                kind: .secret, placeholder: "sk_…"
            ),
            SourceField(
                id: "projectID", label: "Project ID",
                help: "Only when the key can read more than one project: the ID of the project to show, from "
                    + "RevenueCat › Project settings › General. Leave it empty otherwise; Duostore finds the project.",
                kind: .text, isOptional: true, placeholder: "proj1a2b3c4d",
                link: link("Open the RevenueCat dashboard", "https://app.revenuecat.com"), isEditable: true
            )
        ],
        invalidKeyMessage: SourceError.invalidKey.sentence(for: .revenueCat),
        note: "Reads the overview of one RevenueCat project: active subscriptions, active trials, MRR and the "
            + "last 28 days’ revenue, and with one more permission their daily charts. It only reads; nothing is "
            + "written to RevenueCat. RevenueCat gives these for the whole project, not per app.",
        steps: [
            "In the RevenueCat dashboard, open your project and go to Project settings › API keys.",
            "Choose “+ New secret API key”, name it (for example “Duostore”) and choose version V2.",
            "Give it read-only permissions: charts_metrics:overview:read and charts_metrics:charts:read (Charts & "
                + "Metrics), and project_configuration:projects:read (Project Configuration). Nothing else is needed. "
                + "charts_metrics:charts:read is for the daily charts; the connection works without it.",
            "Copy the key; it starts with sk_. Paste it below."
        ],
        links: [
            link("Open the RevenueCat dashboard", "https://app.revenuecat.com"),
            link("RevenueCat’s guide to API keys", "https://www.revenuecat.com/docs/projects/authentication"),
            link("RevenueCat’s API v2 reference", "https://www.revenuecat.com/docs/api-v2")
        ].compactMap(\.self)
    )

    private static func link(_ title: String, _ address: String) -> SourceLink? {
        URL(string: address).map { SourceLink(title: title, url: $0) }
    }

    public static func secret(from fields: [String: String]) throws -> Data {
        guard let key = fields["apiKey"], key.utf8.count <= maxKeyBytes else { throw SourceError.invalidKey }
        let credentials = try RevenueCatCredentials(apiKey: key, projectID: fields["projectID"])
        guard let data = try? JSONEncoder().encode(credentials) else { throw SourceError.invalidKey }
        return data
    }

    public let account: String
    let client: RevenueCatClient
    let projectID: String?
    private let now: @Sendable () -> Date

    public init(secret: Data, transport: any HTTPTransport, now: @escaping @Sendable () -> Date) throws {
        self.now = now
        let credentials = try Self.credentials(secret)
        projectID = credentials.projectID
        account = credentials.projectID.map { "Secret API key · \($0)" } ?? "Secret API key"
        client = RevenueCatClient(apiKey: credentials.apiKey, transport: transport)
    }

    /// Finds the project and reads its overview, so a key that cannot read one of them is refused now. The daily
    /// charts are not checked: the connection works without them.
    public func test() async throws {
        _ = try await metrics()
    }

    public func fetch(progress: @escaping @Sendable (Double) -> Void) async throws -> SourceSnapshot {
        var metrics = try await metrics()
        metrics.charts = try await charts(projectID: metrics.projectID)
        progress(1)
        return SourceSnapshot(subscriptions: metrics)
    }

    /// The entered project, or the key's only project, then its overview.
    func metrics() async throws -> RevenueCatMetrics {
        let project: (id: String, name: String?) = if let projectID {
            (projectID, nil)
        } else {
            try await onlyProject()
        }
        let overview: RCOverview
        do {
            overview = try await client.overview(projectID: project.id)
        } catch SourceError.http(status: 404, _) {
            throw Self.unknownProject(project.id)
        }
        return RevenueCatMetrics(
            projectID: project.id, projectName: project.name,
            currency: overview.currency ?? RevenueCatClient.currency,
            metrics: overview.metrics.filter(\.value.isFinite).map { metric in
                RevenueCatMetric(
                    id: metric.id, name: metric.name, value: metric.value, period: metric.period,
                    updatedAt: metric.lastUpdatedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) }
                )
            }
        )
    }

    /// The daily charts, each read on its own. All need the same permission, so after one refusal the rest are not
    /// asked for.
    private func charts(projectID: String) async throws -> RevenueCatCharts {
        let now = now()
        var charts: [RevenueCatChart] = []
        for name in RCChartName.allCases {
            try Task.checkCancellation()
            let (state, chart) = try await softRead {
                try await client.chart(name, projectID: projectID, now: now)
            }
            if state == .notAllowed {
                return RevenueCatCharts(charts: RCChartName.allCases.map {
                    RevenueCatChart(id: $0.figureID, state: .notAllowed)
                })
            }
            charts.append(chart ?? RevenueCatChart(id: name.figureID, state: state))
        }
        return RevenueCatCharts(charts: charts)
    }

    /// Why daily charts are missing after a good sync.
    public static func notes(for snapshot: SourceSnapshot) -> [String] {
        LiveStore.revenueCatChartNotes(snapshot.subscriptions?.charts)
    }

    private func onlyProject() async throws -> (id: String, name: String?) {
        let (projects, more) = try await client.projects(limit: Self.projectProbe)
        guard let first = projects.first else { throw Self.noProject }
        guard projects.count == 1, !more else { throw Self.severalProjects }
        return (first.id, first.name)
    }

    static let noProject = SourceFailure("RevenueCat shows no project for this key. Check that the key "
        + "belongs to the project you want to show, or create a new key there.")

    static let severalProjects = SourceFailure("This key can read more than one RevenueCat project. Enter the "
        + "Project ID of the one to show; it is in RevenueCat › Project settings › General.")

    static func unknownProject(_ id: String) -> SourceFailure {
        SourceFailure("RevenueCat has no project \(id) for this key. Check the Project ID in RevenueCat › "
            + "Project settings › General, or leave it empty.")
    }

    private static func credentials(_ secret: Data) throws -> RevenueCatCredentials {
        guard let credentials = try? JSONDecoder().decode(RevenueCatCredentials.self, from: secret),
              RevenueCatCredentials.isSecretKey(credentials.apiKey),
              credentials.projectID.map(RevenueCatCredentials.isProjectID) ?? true
        else { throw SourceError.invalidKey }
        return credentials
    }
}

// MARK: - Editing

public extension RevenueCatConnector {
    /// The project id, when one was entered. Never the key.
    static func currentValues(from secret: Data) throws -> [String: String] {
        try credentials(secret).projectID.map { ["projectID": $0] } ?? [:]
    }

    /// The same key with the project id from `fields`; an empty one lets Duostore find the project.
    static func secret(updating secret: Data, with fields: [String: String]) throws -> Data {
        let old = try credentials(secret)
        let updated = try RevenueCatCredentials(apiKey: old.apiKey, projectID: fields["projectID"])
        guard let data = try? JSONEncoder().encode(updated) else { throw SourceError.invalidKey }
        return data
    }
}

extension RevenueCatConnector: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "RevenueCatConnector(\(account))"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: ["account": account], displayStyle: .struct)
    }
}
