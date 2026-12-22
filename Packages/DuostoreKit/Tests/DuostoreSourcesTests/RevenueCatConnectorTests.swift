import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = RevenueCatFixtures

/// The RevenueCat connector on its own: the form, the key checks, the overview read and editing.
struct RevenueCatConnectorTests {
    private let now: @Sendable () -> Date = { Date(timeIntervalSince1970: 1_796_119_200) }

    private func connector(_ transport: ScriptedTransport, project: String? = nil) throws -> RevenueCatConnector {
        try RevenueCatConnector(secret: Fixtures.secret(project: project), transport: transport, now: now)
    }

    @Test func theFormAsksForASecretKeyAndAnOptionalProject() {
        let descriptor = RevenueCatConnector.descriptor
        #expect(descriptor.kind == .revenueCat)
        #expect(descriptor.fields.map(\.id) == ["apiKey", "projectID"])
        #expect(descriptor.fields.map(\.kind) == [.secret, .text])
        #expect(descriptor.fields[0].label == "Secret API key")
        #expect(!descriptor.fields[0].isEditable)
        #expect(descriptor.fields[1].isOptional)
        #expect(descriptor.fields[1].isEditable)
        #expect(descriptor.fields[1].placeholder == "proj1a2b3c4d")
        #expect(descriptor.canEdit)
        #expect(descriptor.steps.count == 4)
        #expect(descriptor.steps.joined().contains("charts_metrics:overview:read"))
        #expect(descriptor.steps.joined().contains("charts_metrics:charts:read"))
        #expect(descriptor.links.count == 3)
        #expect(descriptor.links
            .allSatisfy { $0.url.scheme == "https" && $0.url.host()?.hasSuffix("revenuecat.com") == true })
        #expect(descriptor.note.contains("nothing is written"))
    }

    @Test func onlyASecretKeyIsTaken() throws {
        let refused = [
            "", "appl_PUBLICKEY01", "sk_", "sk_ HAS SPACE", "sk_LINE\r\nX-Other: 1", "sk_ÜNICODE0001",
            "sk_" + String(repeating: "a", count: 1100)
        ]
        for key in refused {
            #expect(throws: SourceError.invalidKey) {
                _ = try RevenueCatConnector.secret(from: Fixtures.fields(key: key))
            }
        }
        #expect(throws: RevenueCatCredentials.badProjectID) {
            _ = try RevenueCatConnector.secret(from: Fixtures.fields(project: "proj/../other"))
        }
        let trimmed = try RevenueCatConnector.secret(from: Fixtures.fields(key: " \(Fixtures.key)\n", project: " "))
        let credentials = try JSONDecoder().decode(RevenueCatCredentials.self, from: trimmed)
        #expect(try credentials == RevenueCatCredentials(apiKey: Fixtures.key, projectID: nil))
        #expect(throws: SourceError.invalidKey) {
            _ = try RevenueCatConnector(secret: Data("{}".utf8), transport: ScriptedTransport(), now: now)
        }
    }

    @Test func theTestFindsTheOnlyProjectAndReadsItsOverview() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        try await connector(transport).test()
        let requests = transport.requests
        #expect(requests.map { $0.url?.path } == [Fixtures.projectsPath, Fixtures.overviewPath()])
        #expect(requests.first?.url?.query == "limit=2")
        #expect(requests.last?.url?.query == "currency=USD")
        #expect(requests.last?.url?.host() == "api.revenuecat.com")
        for request in requests {
            #expect(request.httpMethod == "GET")
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer \(Fixtures.key)")
        }
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func severalOrNoProjectsAskForTheProjectID() async {
        let cases: [(Data, SourceFailure)] = [
            (Fixtures.projects(["proj1", "proj2"]), RevenueCatConnector.severalProjects),
            (
                Fixtures.projects(["proj1"], next: "/v2/projects?starting_after=proj1"),
                RevenueCatConnector.severalProjects
            ),
            (Fixtures.projects([]), RevenueCatConnector.noProject)
        ]
        for (body, failure) in cases {
            let transport = ScriptedTransport()
            transport.enqueue(path: Fixtures.projectsPath, body: body)
            await #expect(throws: failure) { try await connector(transport).test() }
            #expect(transport.requests.count == 1)
        }
    }

    @Test func anEnteredProjectIsReadDirectly() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.overviewPath("proj9z8y7x"), body: Fixtures.overview())
        Fixtures.scriptCharts(transport, "proj9z8y7x")
        let snapshot = try await connector(transport, project: "proj9z8y7x").fetch { _ in }
        #expect(transport.requests.map { $0.url?.path } == [Fixtures.overviewPath("proj9z8y7x")]
            + Fixtures.chartNames.map { Fixtures.chartPath($0, "proj9z8y7x") })
        #expect(snapshot.subscriptions?.projectID == "proj9z8y7x")
        #expect(snapshot.subscriptions?.projectName == nil)

        let missing = ScriptedTransport()
        missing.enqueue(path: Fixtures.overviewPath("proj9z8y7x"), status: 404, body: Data())
        await #expect(throws: RevenueCatConnector.unknownProject("proj9z8y7x")) {
            try await connector(missing, project: "proj9z8y7x").test()
        }
    }

    @Test func aFetchKeepsWhatRevenueCatSent() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptSync(transport)
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.apps.isEmpty)
        #expect(snapshot.reviews.isEmpty)
        let metrics = try #require(snapshot.subscriptions)
        #expect(metrics.projectID == Fixtures.project)
        #expect(metrics.projectName == Fixtures.projectName)
        #expect(metrics.currency == "USD")
        #expect(metrics.metrics.map(\.id) == Fixtures.metrics.map(\.id))
        #expect(metrics.metric("revenue")?.periodDays == 28)
        #expect(metrics.metric("mrr")?.periodDays == 0)
        #expect(metrics.metric("mrr")?.updatedAt == Date(timeIntervalSince1970: 1_796_117_400))
    }

    @Test func failuresCarryNoResponseText() async {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.projectsPath, body: Data("{\"secret detail\": true}".utf8))
        await #expect(throws: SourceError.badResponse) { try await connector(transport).test() }
        for (status, error) in [
            (401, SourceError.unauthorized),
            (403, .forbidden),
            (500, .http(status: 500, code: nil))
        ] {
            let failing = ScriptedTransport()
            failing.enqueue(path: Fixtures.projectsPath, status: status, body: Data("secret detail".utf8))
            await #expect(throws: error) { try await connector(failing).test() }
        }
        let limited = ScriptedTransport()
        limited.enqueue(path: Fixtures.projectsPath, status: 429, headers: ["Retry-After": "30"], body: Data())
        await #expect(throws: SourceError.rateLimited(retryAfter: 30)) { try await connector(limited).test() }
    }

    @Test func revenueCatSentencesNameRevenueCat() {
        #expect(SourceError.unauthorized.sentence(for: .revenueCat).hasPrefix("RevenueCat did not accept this key"))
        #expect(SourceError.forbidden.sentence(for: .revenueCat).hasPrefix("RevenueCat did not accept this key"))
        #expect(SourceError.invalidKey.sentence(for: .revenueCat).contains("sk_"))
        #expect(SourceError.offline
            .sentence(for: .revenueCat) == "Can't reach RevenueCat. Check this Mac's internet connection.")
    }

    @Test func editingChangesOnlyTheProjectAndNeverShowsTheKey() throws {
        let secret = try Fixtures.secret(project: "proj1")
        #expect(try RevenueCatConnector.currentValues(from: secret) == ["projectID": "proj1"])
        #expect(try RevenueCatConnector.currentValues(from: Fixtures.secret()).isEmpty)
        let updated = try RevenueCatConnector.secret(updating: secret, with: ["projectID": "proj2"])
        let credentials = try JSONDecoder().decode(RevenueCatCredentials.self, from: updated)
        #expect(credentials.apiKey == Fixtures.key)
        #expect(credentials.projectID == "proj2")
        let cleared = try RevenueCatConnector.secret(updating: secret, with: [:])
        #expect(try JSONDecoder().decode(RevenueCatCredentials.self, from: cleared).projectID == nil)
        #expect(throws: SourceError.invalidKey) {
            _ = try RevenueCatConnector.secret(updating: Data("{}".utf8), with: [:])
        }
    }

    @Test func theConnectorNeverPrintsTheKey() throws {
        let connector = try connector(ScriptedTransport(), project: "proj1")
        #expect(connector.account == "Secret API key · proj1")
        let printed = [
            connector.description, connector.debugDescription, String(reflecting: connector),
            "\(Mirror(reflecting: connector).children.map(\.value))"
        ]
        for text in printed {
            #expect(!text.contains(Fixtures.key))
        }
    }
}
