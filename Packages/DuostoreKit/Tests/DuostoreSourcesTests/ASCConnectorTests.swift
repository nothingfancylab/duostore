import CryptoKit
import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Collects progress values from a `@Sendable` closure.
private final class ProgressLog: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [Double] = []

    var values: [Double] {
        lock.withLock { seen }
    }

    func add(_ value: Double) {
        lock.withLock { seen.append(value) }
    }
}

struct ASCConnectorTests {
    private static let issuer = "00000000-0000-0000-0000-000000000000"
    private static let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00:00Z

    private static func fields(key: String = P256.Signing.PrivateKey().pemRepresentation) -> [String: String] {
        ["issuerID": issuer, "keyID": "DEMOKEY01", "privateKey": key]
    }

    private func connector(_ transport: ScriptedTransport, key: String? = nil) throws -> ASCConnector {
        let secret = try ASCConnector.secret(from: key.map { Self.fields(key: $0) } ?? Self.fields())
        return try ASCConnector(secret: secret, transport: transport, now: { Self.fixedNow })
    }

    private func versions(_ app: ASCFixtures.App) -> String {
        "/v1/apps/\(app.id)/appStoreVersions"
    }

    private func reviews(_ app: ASCFixtures.App) -> String {
        "/v1/apps/\(app.id)/customerReviews"
    }

    // MARK: secret

    @Test func secretRoundTripsAndTheAccountNamesOnlyTheKeyID() throws {
        let transport = ScriptedTransport()
        let connector = try connector(transport)
        #expect(connector.account == "API key · DEMOKEY01")
        #expect(transport.requests.isEmpty)
    }

    @Test func aKeyWithWindowsLineEndingsOrBlankLinesAroundItIsAccepted() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        _ = try connector(ScriptedTransport(), key: pem.replacingOccurrences(of: "\n", with: "\r\n"))
        _ = try connector(ScriptedTransport(), key: "\n\n" + pem + "\n\n")
    }

    @Test func valuesThatAreNotAKeyAreRefused() {
        let publicKey = P256.Signing.PrivateKey().publicKey.pemRepresentation
        let huge = String(repeating: "A", count: 5 * 1024 * 1024)
        var noIssuer = Self.fields()
        noIssuer["issuerID"] = "  "
        var noKeyID = Self.fields()
        noKeyID["keyID"] = nil
        let refused = [
            noIssuer, noKeyID, Self.fields(key: ""), Self.fields(key: publicKey), Self.fields(key: huge),
            Self.fields(key: "not a key"), [:]
        ]
        for fields in refused {
            #expect(throws: SourceError.invalidKey) {
                _ = try ASCConnector.secret(from: fields)
            }
        }
    }

    @Test func aSecretThatDoesNotDecodeIsRefused() {
        for secret in [Data(), Data("{}".utf8), Data([0xFF, 0xFE])] {
            #expect(throws: SourceError.invalidKey) {
                _ = try ASCConnector(secret: secret, transport: ScriptedTransport(), now: { Self.fixedNow })
            }
        }
    }

    @Test func descriptorHasTheThreeFields() {
        let descriptor = ASCConnector.descriptor
        #expect(descriptor.kind == .appStoreConnect)
        #expect(descriptor.fields.map(\.id) == ["issuerID", "keyID", "privateKey"])
        #expect(descriptor.fields.map(\.label) == ["Issuer ID", "Key ID", "Private key"])
        #expect(descriptor.fields.map(\.kind) == [.text, .text, .keyFile(extensions: ["p8"])])
    }

    @Test func printingTheConnectorShowsNoKeyAndNoIssuer() throws {
        let pem = P256.Signing.PrivateKey().pemRepresentation
        let connector = try connector(ScriptedTransport(), key: pem)
        let body = pem.split(separator: "\n")[1]
        var dumped = ""
        dump(connector, to: &dumped)
        for text in [String(describing: connector), String(reflecting: connector), dumped] {
            #expect(!text.contains(body))
            #expect(!text.contains("PRIVATE KEY"))
            #expect(!text.contains(Self.issuer))
        }
    }

    // MARK: fetch

    /// Two apps: the first with three iOS versions, one Mac version and three reviews; the second with nothing.
    private func twoApps() -> ScriptedTransport {
        let transport = ScriptedTransport()
        let first = ASCFixtures.plumeroot
        let second = ASCFixtures.nimblefig
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([first, second]))
        transport.enqueue(path: versions(first), body: ASCFixtures.versionsPage([
            .init(id: "v1", versionString: "2.0", state: "READY_FOR_DISTRIBUTION", createdDate: "2026-10-01T10:00:00Z"),
            .init(id: "v2", versionString: "2.1", state: "IN_REVIEW", createdDate: "2026-11-20T10:00:00Z"),
            .init(id: "v0", versionString: "1.9", state: "REPLACED_WITH_NEW_VERSION",
                  createdDate: "2026-08-01T10:00:00Z"),
            .init(id: "m1", versionString: "1.4", platform: "MAC_OS", state: "READY_FOR_DISTRIBUTION",
                  createdDate: "2026-09-01T10:00:00Z")
        ]))
        transport.enqueue(path: reviews(first),
                          body: ASCFixtures.reviewsPage(0 ..< 3, responses: [1], pendingResponses: [2]))
        transport.enqueue(path: versions(second), body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: reviews(second), body: ASCFixtures.reviewsPage(0 ..< 0))
        return transport
    }

    @Test func fetchMapsAppsAndListings() async throws {
        let transport = twoApps()
        let first = ASCFixtures.plumeroot
        let second = ASCFixtures.nimblefig
        let log = ProgressLog()
        let snapshot = try await connector(transport).fetch { log.add($0) }

        #expect(snapshot.apps.map(\.id.rawValue) == [first.id, second.id])
        #expect(snapshot.apps.map(\.name) == ["Plumeroot", "Nimblefig"])
        #expect(snapshot.apps.map(\.tint) == [.lime, .cyan])
        #expect(snapshot.apps.map(\.isPinned) == [true, true])
        #expect(snapshot.apps[0].listings == [
            StoreListing(store: .appStore, version: "2.0", status: .live),
            StoreListing(store: .appStore, version: "2.1", status: .inReview),
            StoreListing(store: .appStore, version: "1.4", status: .live)
        ])
        #expect(snapshot.apps[1].listings.isEmpty)
        #expect(snapshot.apps[1].worstStatus.sentence == "not on any store yet")
        #expect(snapshot.previousVersions == [AppID(rawValue: first.id): "1.9"])
        #expect(log.values == [0.5, 1])
        #expect(transport.unscriptedRequests.isEmpty)
        #expect(transport.requests.compactMap(\.url?.path) == [
            "/v1/apps", versions(first), reviews(first), versions(second), reviews(second)
        ])
    }

    @Test func fetchMapsReviewsWithoutVersionOrLanguage() async throws {
        let snapshot = try await connector(twoApps()).fetch { _ in }
        #expect(snapshot.reviews.map(\.id.rawValue) == ["review-0", "review-1", "review-2"])
        let review = snapshot.reviews[0]
        #expect(review.app == AppID(rawValue: ASCFixtures.plumeroot.id))
        #expect(review.store == .appStore)
        #expect(review.version == nil)
        #expect(review.language == nil)
        #expect(review.translation == nil)
        #expect(review.stars == 1)
        #expect(review.author == "reader0")
        #expect(review.country == "United States")
        #expect(review.title == "Title 0")
        #expect(review.state == .needsReply)
        #expect(review.reply == nil)
        let replied = snapshot.reviews[1]
        #expect(replied.state == .replied)
        #expect(replied.reply == ReviewReply(
            text: "Thank you, reader 1.", date: Date(timeIntervalSince1970: 1_796_029_200), viaMCP: false
        ))
        // A response that is not published yet still counts as replied.
        #expect(snapshot.reviews[2].state == .replied)
    }

    @Test func aVersionInPreparationDoesNotHideTheLiveOne() {
        func version(_ name: String, _ state: String, _ seconds: TimeInterval) -> ASCVersion {
            ASCVersion(id: name, versionString: name, platform: "IOS", state: state,
                       createdDate: Date(timeIntervalSince1970: seconds))
        }
        let draft = ASCConnector.listings([
            version("1.1", "PREPARE_FOR_SUBMISSION", 300), version("1.0", "READY_FOR_DISTRIBUTION", 200),
            version("0.9", "REPLACED_WITH_NEW_VERSION", 100)
        ])
        #expect(draft.listings == [
            StoreListing(store: .appStore, version: "1.0", status: .live),
            StoreListing(store: .appStore, version: "1.1", status: .draft)
        ])
        // The previous version is the one before the live one, not the live one itself.
        #expect(draft.previous == "0.9")
        let rejected = ASCConnector.listings([
            version("1.4", "REJECTED", 300), version("1.3", "READY_FOR_DISTRIBUTION", 200)
        ])
        #expect(rejected.listings.map(\.status) == [.live, .rejected])
        #expect(rejected.previous == nil)
        // An older version that is not live adds nothing next to the live one.
        let liveNewest = ASCConnector.listings([
            version("2.0", "READY_FOR_DISTRIBUTION", 300), version("1.9", "DEVELOPER_REJECTED", 200)
        ])
        #expect(liveNewest.listings == [StoreListing(store: .appStore, version: "2.0", status: .live)])
    }

    @Test func anUnknownStateOnTheNewestVersionFallsBackToTheNextMappedOne() {
        func version(_ name: String, _ state: String, _ seconds: TimeInterval, platform: String = "IOS") -> ASCVersion {
            ASCVersion(id: name, versionString: name, platform: platform, state: state,
                       createdDate: Date(timeIntervalSince1970: seconds))
        }
        let mapped = ASCConnector.listings([
            version("3.0", "SOMETHING_NEW", 300), version("2.9", "READY_FOR_DISTRIBUTION", 200),
            version("2.8", "REPLACED_WITH_NEW_VERSION", 100)
        ])
        #expect(mapped.listings == [StoreListing(store: .appStore, version: "2.9", status: .live)])
        #expect(mapped.previous == "2.8")
        let unknownOnly = ASCConnector.listings([version("1.0", "SOMETHING_NEW", 100)])
        #expect(unknownOnly.listings.isEmpty)
        #expect(unknownOnly.previous == nil)
        let single = ASCConnector.listings([version("1.0", "PREPARE_FOR_SUBMISSION", 100)])
        #expect(single.listings == [StoreListing(store: .appStore, version: "1.0", status: .draft)])
        #expect(single.previous == nil)
        // The previous version comes from the first platform that has a listing.
        let twoPlatforms = ASCConnector.listings([
            version("9.0", "SOMETHING_NEW", 300, platform: "TV_OS"), version(
                "8.0",
                "SOMETHING_NEW",
                200,
                platform: "TV_OS"
            ),
            version("2.0", "READY_FOR_DISTRIBUTION", 300), version("1.0", "REPLACED_WITH_NEW_VERSION", 100)
        ])
        #expect(twoPlatforms.listings.map(\.version) == ["2.0"])
        #expect(twoPlatforms.previous == "1.0")
    }

    @Test func anAccountWithoutAppsGivesAnEmptySnapshot() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([]))
        let log = ProgressLog()
        let snapshot = try await connector(transport).fetch { log.add($0) }
        #expect(snapshot == SourceSnapshot())
        #expect(log.values == [1])
        #expect(transport.requests.count == 1)
    }

    @Test func theSixthAppIsNotPinnedAndTintsWrap() async throws {
        let transport = ScriptedTransport()
        let apps = (1 ... 8).map {
            ASCFixtures.App(id: "640000010\($0)", name: "App \($0)", bundleID: "example.app\($0)")
        }
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(apps))
        for app in apps {
            transport.enqueue(path: versions(app), body: ASCFixtures.versionsPage([]))
            transport.enqueue(path: reviews(app), body: ASCFixtures.reviewsPage(0 ..< 0))
        }
        let snapshot = try await connector(transport).fetch { _ in }
        #expect(snapshot.apps.map(\.isPinned) == [true, true, true, true, true, false, false, false])
        #expect(snapshot.apps[7].tint == snapshot.apps[0].tint)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test(arguments: [(["Retry-After": "120"], 120.0), ([:], nil)] as [([String: String], TimeInterval?)])
    func aRateLimitOnTheSecondAppFailsTheWholeFetch(headers: [String: String], retryAfter: TimeInterval?) async throws {
        let transport = ScriptedTransport()
        let first = ASCFixtures.plumeroot
        let second = ASCFixtures.nimblefig
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([first, second]))
        transport.enqueue(path: versions(first), body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: reviews(first), body: ASCFixtures.reviewsPage(0 ..< 2))
        transport.enqueue(path: versions(second), body: ASCFixtures.versionsPage([]))
        transport.enqueue(path: reviews(second), status: 429, headers: headers,
                          body: ASCFixtures.errorBody(status: "429", code: "RATE_LIMIT"))
        let connector = try connector(transport)
        do {
            _ = try await connector.fetch { _ in }
            Issue.record("the fetch should have failed")
        } catch {
            #expect(error as? SourceError == .rateLimited(retryAfter: retryAfter))
            #expect(!String(reflecting: error).contains(ASCFixtures.errorDetail))
        }
    }

    @Test func makesOneReadAndPassesFailuresOn() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage([ASCFixtures.plumeroot]))
        try await connector(transport).test()
        #expect(transport.requests.count == 1)
        let refused = ScriptedTransport()
        refused.enqueue(
            path: "/v1/apps",
            status: 401,
            body: ASCFixtures.errorBody(status: "401", code: "NOT_AUTHORIZED")
        )
        await #expect(throws: SourceError.unauthorized) {
            try await connector(refused).test()
        }
    }
}
