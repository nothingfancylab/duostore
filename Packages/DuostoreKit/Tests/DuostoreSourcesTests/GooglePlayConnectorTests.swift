import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures
private typealias Connector = GooglePlayConnector

/// The Google Play connector: its form, its test read, and apps and reviews mapped to the app's model.
struct GooglePlayConnectorTests {
    private static let fixedNow = Date(timeIntervalSince1970: 1_796_119_200)

    private func connector(_ transport: ScriptedTransport, packages: String = "com.example.app") throws -> Connector {
        try GooglePlayConnector(
            secret: Fixtures.secret(packages: packages),
            transport: transport,
            now: { Self.fixedNow }
        )
    }

    @Test func theFormAsksForTheKeyFileAndThePackageNames() {
        let descriptor = GooglePlayConnector.descriptor
        #expect(descriptor.kind == .googlePlay)
        #expect(descriptor.fields.map(\.id) == ["serviceAccountKey", "packageNames", "reportsAddress"])
        #expect(descriptor.fields[0].kind == .keyFile(extensions: ["json"]))
        #expect(descriptor.fields[1].placeholder == "com.example.app, com.example.other")
        #expect(descriptor.steps.count == 6)
        #expect(descriptor.invalidKeyMessage.contains("JSON key file"))
        #expect(descriptor.note.contains("last week"))
        #expect(descriptor.fields.map(\.isEditable) == [false, true, true])
        // One link per page the steps mention, in their order, then Google's guide.
        let links = descriptor.links + [descriptor.fields[1].link].compactMap(\.self)
        #expect(links.map(\.url.absoluteString) == [
            "https://console.cloud.google.com/iam-admin/serviceaccounts",
            "https://console.developers.google.com/apis/api/androidpublisher.googleapis.com/",
            "https://console.cloud.google.com/apis/library/playdeveloperreporting.googleapis.com",
            "https://play.google.com/console/users-and-permissions",
            "https://developers.google.com/android-publisher/getting_started",
            "https://play.google.com/console"
        ])
        #expect(links.allSatisfy { $0.url.scheme == "https" })
        // The rates' own API is an extra: the step says that the rest works without it.
        let step = descriptor.steps.first { $0.contains("Google Play Developer Reporting API") }
        #expect(step?.contains("Without it") == true)
    }

    @Test func theSecretRoundTripsAndTheAccountShowsTheEmailOnly() throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        #expect(connector.account == "Service account · \(Fixtures.email)")
        #expect(!String(describing: connector).contains("KEY"))
        #expect(transport.requests.isEmpty)
    }

    @Test func valuesThatAreNotAKeyAreRefused() {
        let huge = Fixtures.fields(keyFile: String(repeating: " ", count: 17 * 1024) + Fixtures.keyFile())
        for fields in [[:], Fixtures.fields(keyFile: "not json"), huge] {
            #expect(throws: SourceError.invalidKey) { _ = try GooglePlayConnector.secret(from: fields) }
        }
        #expect(throws: GooglePlayCredentials.noPackages) {
            _ = try GooglePlayConnector.secret(from: ["serviceAccountKey": Fixtures.keyFile()])
        }
        for secret in [Data(), Data("{}".utf8)] {
            #expect(throws: SourceError.invalidKey) {
                _ = try GooglePlayConnector(secret: secret, transport: ScriptedTransport(), now: { Self.fixedNow })
            }
        }
    }

    @Test func theTestReadsEachAppOnceAndNamesAPackageGoogleDoesNotKnow() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport, packages: "com.example.app com.example.other")
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(
            path: Fixtures.reviewsPath("com.example.app"),
            query: ["maxResults": "1"],
            body: Fixtures.page([])
        )
        transport.enqueue(path: Fixtures.reviewsPath("com.example.other"), status: 404, body: Data())
        await #expect(throws: GooglePlayConnector.unknownPackage("com.example.other")) { try await connector.test() }
        #expect(GooglePlayConnector.unknownPackage("com.example.other").message.contains("com.example.other"))
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func eachPackageIsAnAppOnGooglePlayWithoutAStatus() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport, packages: "com.example.app, com.example.other")
        Fixtures.scriptSync(transport, ["com.example.app": [Fixtures.review("r1")], "com.example.other": []])
        let snapshot = try await connector.fetch { _ in }

        #expect(snapshot.apps.map(\.name) == ["com.example.app", "com.example.other"])
        let app = try #require(snapshot.apps.first)
        #expect(app.id == AppID(rawValue: "com.example.app"))
        #expect(app.listings.isEmpty)
        #expect(app.stores == [.googlePlay])
        #expect(app.worstStatus == StatusSentence(
            level: .inactive,
            sentence: "on Google Play, release status not read"
        ))
        #expect(snapshot.sales.isEmpty)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func reviewsMapToTheAppsModel() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        var replied = GooglePlayFixtures.Comment(stars: 5, language: "pt_BR")
        replied.reply = "Thank you."
        Fixtures.scriptSync(transport, ["com.example.app": [Fixtures.review("r1"), Fixtures.review("r2", replied)]])
        let reviews = try await connector.fetch { _ in }.reviews

        #expect(reviews.first == Review(
            id: ReviewID(rawValue: "com.example.app/r1"), app: AppID(rawValue: "com.example.app"), store: .googlePlay,
            version: "2.1.0", country: "", language: "English", stars: 4, author: "Sample Reviewer",
            date: Date(timeIntervalSince1970: 1_796_032_800), title: nil, body: "Works well offline.",
            translation: nil, reply: nil, state: .needsReply
        ))
        #expect(reviews.last?.language == "Portuguese")
        #expect(reviews.last?.state == .replied)
        #expect(reviews.last?.reply == ReviewReply(
            text: "Thank you.", date: Date(timeIntervalSince1970: 1_796_036_400), viaMCP: false
        ))
    }

    @Test func aReplyGoesToThePackageInTheReviewID() async throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.reviewsPath("com.example.app") + "/r1:reply", body: Fixtures.data([:]))
        try await connector.reply("Thanks", toReview: "com.example.app/r1")
        #expect(transport.unscriptedRequests.isEmpty)

        for id in ["r1", "com.example.other/r1", "com.example.app/", "../x/r1"] {
            await #expect(throws: ReplyError.unknownReview) { try await connector.reply("Thanks", toReview: id) }
        }
        #expect(transport.requests.count == 2)
    }
}
