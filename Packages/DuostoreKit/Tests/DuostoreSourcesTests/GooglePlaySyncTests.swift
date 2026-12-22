import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = GooglePlayFixtures
private typealias Support = SyncTestSupport

/// Google Play next to App Store Connect: connecting, the Sources row, the overview and replies.
struct GooglePlaySyncTests {
    private static let package = "com.example.app"
    private static let waiting = ReviewID(rawValue: "com.example.app/r1")

    private let clock = TestClock()
    private let secrets = InMemorySecretStore()

    /// Google Play connected and synced once with r1 (waiting) and r2 (replied); App Store Connect too
    /// when `withAppStore`.
    private func synced(_ transport: ScriptedTransport, withAppStore: Bool = false) async throws -> SourceSync {
        try secrets.save(Fixtures.secret(), account: SourceKind.googlePlay.rawValue)
        if withAppStore {
            try secrets.save(Support.secret(), account: Support.account)
            Support.scriptSync(transport, Support.apps(1))
        }
        var replied = GooglePlayFixtures.Comment()
        replied.reply = "Thanks."
        Fixtures.scriptSync(transport, [Self.package: [Fixtures.review("r1"), Fixtures.review("r2", replied)]])
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        return sync
    }

    private func row(_ sync: SourceSync) async throws -> SourceStatus? {
        try await sync.sources().first { $0.kind == .googlePlay }
    }

    @Test func googlePlayIsOfferedAndConnects() async throws {
        let transport = ScriptedTransport()
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        #expect(sync.descriptor(for: .googlePlay) == GooglePlayConnector.descriptor)
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.reviewsPath(Self.package), body: Fixtures.page([]))
        transport.enqueue(path: Fixtures.reviewsPath(Self.package), body: Fixtures.page([Fixtures.review("r1")]))
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        PlayVitalsFixtures.scriptNoVitals(transport)
        try await sync.connect(.googlePlay, fields: Fixtures.fields())

        #expect(try secrets.read(account: "googlePlay") != nil)
        #expect(await Support.eventually { await (try? row(sync))??.lastSync != nil })
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.account == "Service account · \(Fixtures.email)")
        #expect(row.detail == "Last pull finished without errors. "
            + "Google Play gives only reviews written or changed in the last week; "
            + "Duostore keeps the ones it has read since the first sync.")
        #expect(row.apps == [AppID(rawValue: Self.package)])
    }

    @Test func aRefusedReportingScopeKeepsTheReviewsAndSaysWhatToEnable() async throws {
        let transport = ScriptedTransport()
        transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
        transport.enqueue(path: Fixtures.tokenPath, status: 400, body: Data())
        let sync = try await synced(transport)
        #expect(try await sync.store.reviews(ReviewQuery(store: .all, view: .all)).count == 2)
        let row = try #require(try await row(sync))
        #expect(row.state == .synced)
        #expect(row.detail?.contains("enable the Google Play Developer Reporting API") == true)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func connectingIsRefusedWithGooglePlaySentences() async {
        let cases: [(Int, String)] = [
            (401, SourceError.unauthorized.sentence(for: .googlePlay)),
            (403, SourceError.forbidden.sentence(for: .googlePlay)),
            (404, GooglePlayConnector.unknownPackage(Self.package).message),
            (500, "Google Play is not answering. Try again later.")
        ]
        for (status, sentence) in cases {
            let transport = ScriptedTransport()
            let sync = SourceSync(secrets: InMemorySecretStore(), transport: transport, now: { [clock] in clock.now })
            transport.enqueue(path: Fixtures.tokenPath, body: Fixtures.tokenBody())
            transport.enqueue(path: Fixtures.reviewsPath(Self.package), status: status, body: Data())
            await #expect(throws: SourceFailure(sentence)) {
                try await sync.connect(.googlePlay, fields: Fixtures.fields())
            }
            #expect(!sentence.contains("App Store"))
        }
        await #expect(throws: SourceFailure(SourceError.invalidKey.sentence(for: .googlePlay))) {
            try await SourceSync(secrets: secrets, transport: ScriptedTransport(), now: { [clock] in clock.now })
                .connect(.googlePlay, fields: Fixtures.fields(keyFile: "{}"))
        }
    }

    @Test func aGooglePlayOnlySetupHasReviewsButNoNumbers() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        let reviews = try await sync.store.reviews(ReviewQuery(store: .all, view: .all))
        #expect(reviews.map(\.id.rawValue).sorted() == ["com.example.app/r1", "com.example.app/r2"])

        let overview = try await sync.store.overview(MetricQuery(store: .all, range: .last30Days, now: clock.now))
        #expect(overview.kpis.map(\.sub) == [
            "Not available from Google Play", "Needs RevenueCat", "Not available from Google Play",
            "Not available from Google Play"
        ])
        #expect(overview.pulse.map(\.app.name) == [Self.package])
        #expect(overview.attention.map(\.id) == ["reviews-reply"])

        let product = try await sync.store.product(
            AppID(rawValue: Self.package), MetricQuery(store: .all, range: .last30Days, now: clock.now)
        )
        let note = product.provenance["productReviews"]?.rows.last?.text ?? ""
        #expect(note.contains("last week"))
        #expect(product.provenance["health"]?.rows.first?.text == "Not available from Google Play")
    }

    @Test func withBothStoresTheFilterSplitsAppsAndReviews() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport, withAppStore: true)
        let play = try await sync.store.reviews(ReviewQuery(store: .only(.googlePlay), view: .all))
        let appStore = try await sync.store.reviews(ReviewQuery(store: .only(.appStore), view: .all))
        #expect(play.count == 2)
        #expect(appStore.count == 2)
        #expect(play.allSatisfy { $0.store == .googlePlay })

        let onlyPlay = try await sync.store.overview(MetricQuery(store: .only(.googlePlay), range: .last30Days,
                                                                 now: clock.now))
        #expect(onlyPlay.pulse.map(\.app.name) == [Self.package])
        #expect(onlyPlay.kpis.map(\.sub) == [
            "Not available from Google Play", "Needs RevenueCat", "Not available from Google Play",
            "Not available from Google Play"
        ])
        let all = try await sync.store.overview(MetricQuery(store: .all, range: .last30Days, now: clock.now))
        #expect(all.pulse.count == 2)
        #expect(try await sync.store.apps().map(\.stores) == [[.appStore], [.googlePlay]])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aReplyIsPostedToGooglePlayOnce() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        let path = Fixtures.reviewsPath(Self.package) + "/r1:reply"
        transport.enqueue(path: path, body: Fixtures.data(["result": ["replyText": "Thank you."]]))
        let sent = try await sync.sendReply("  Thank you. ", to: Self.waiting)
        #expect(sent.state == .replied)
        #expect(sent.reply == ReviewReply(text: "Thank you.", date: clock.now, viaMCP: false))
        #expect(transport.requests.count { $0.url?.path == path } == 1)

        await #expect(throws: SourceFailure(SourceSync.alreadyReplied)) {
            _ = try await sync.sendReply("Again", to: ReviewID(rawValue: "com.example.app/r2"))
        }
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func aReplyLongerThanGooglePlayAllowsIsNotSent() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport)
        let before = transport.requests.count
        await #expect(throws: ReplyError.tooLong(limit: 350)) {
            _ = try await sync.sendReply(String(repeating: "a", count: 351), to: Self.waiting)
        }
        #expect(transport.requests.count == before)
    }

    @Test func replyFailuresNameGooglePlay() {
        let forbidden = SourceSync.replyFailure(SourceError.forbidden, .googlePlay) as? SourceFailure
        #expect(forbidden?.message.contains("Reply to reviews") == true)
        let limited = SourceSync.replyFailure(SourceError.rateLimited(retryAfter: nil), .googlePlay) as? SourceFailure
        #expect(limited?.message == "Google Play is limiting requests. Try again later.")
        #expect(SourceSync.replyFailure(SourceError.http(status: 404, code: nil), .googlePlay) as? ReplyError
            == .unknownReview)
    }
}
