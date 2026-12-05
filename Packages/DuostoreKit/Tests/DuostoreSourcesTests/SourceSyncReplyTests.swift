import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Support = SyncTestSupport

/// Replies to a connected source: one request, only for a review that waits, and a result that
/// survives a sync that started before it.
struct SourceSyncReplyTests {
    private static let path = "/v1/customerReviewResponses"
    private static let waiting = ReviewID(rawValue: "review-0")

    private let asc = SourceKind.appStoreConnect
    private let clock = TestClock()
    private let secrets = InMemorySecretStore()
    private let app = SyncTestSupport.apps(1)

    /// A sync with one app: review-0 waits, review-1 has a reply.
    private func scriptSync(_ transport: ScriptedTransport, replied: Set<Int> = [1]) {
        transport.enqueue(path: "/v1/apps", body: ASCFixtures.appsPage(app))
        transport.enqueue(path: Support.versions(app[0]), body: ASCFixtures.versionsPage([
            .init(id: "v1", versionString: "1.0", state: "READY_FOR_DISTRIBUTION", createdDate: "2026-10-01T10:00:00Z")
        ]))
        transport.enqueue(path: Support.reviews(app[0]), body: ASCFixtures.reviewsPage(0 ..< 2, responses: replied))
        AnalyticsFixtures.scriptNone(transport, app.map(\.id))
    }

    private func synced(_ transport: any HTTPTransport, script: ScriptedTransport) async throws -> SourceSync {
        try secrets.save(Support.secret(), account: Support.account)
        scriptSync(script)
        let sync = SourceSync(secrets: secrets, transport: transport, now: { [clock] in clock.now })
        await sync.start()
        await sync.stop()
        return sync
    }

    private func accept(_ transport: ScriptedTransport) {
        transport.enqueue(path: Self.path, status: 201, body: ASCFixtures.data(["data": ["id": "response-0"]]))
    }

    private func review(_ sync: SourceSync, _ id: ReviewID = waiting) async throws -> Review? {
        try await sync.store.reviews(ReviewQuery(store: .all, view: .all)).first { $0.id == id }
    }

    private func posts(_ transport: ScriptedTransport) -> [URLRequest] {
        transport.requests.filter { $0.url?.path == Self.path }
    }

    @Test func aReplyIsPostedOnceAndTheReviewReadsAsReplied() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport, script: transport)
        accept(transport)
        let reviews = sync.repositories(mcp: NoMCPRepository()).reviews
        let sent = try await reviews.sendReply("  Thank you for the note.  ", to: Self.waiting)

        #expect(sent.state == .replied)
        #expect(sent.reply == ReviewReply(text: "Thank you for the note.", date: clock.now, viaMCP: false))
        #expect(try await review(sync) == sent)
        #expect(try await reviews.needsReplyCount(.all) == 0)

        let request = try #require(posts(transport).first)
        #expect(posts(transport).count == 1)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization")?.hasPrefix("Bearer ") == true)
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let body = try JSONSerialization.jsonObject(with: #require(request.httpBody)) as? NSDictionary
        #expect(body == [
            "data": [
                "type": "customerReviewResponses",
                "attributes": ["responseBody": "Thank you for the note."],
                "relationships": ["review": ["data": ["type": "customerReviews", "id": "review-0"]]]
            ]
        ] as NSDictionary)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func nothingIsSentForTextOrAReviewThatCannotTakeAReply() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport, script: transport)
        await #expect(throws: ReplyError.empty) { _ = try await sync.sendReply(" \n ", to: Self.waiting) }
        await #expect(throws: ReplyError.unknownReview) {
            _ = try await sync.sendReply("Thanks", to: ReviewID(rawValue: "nope"))
        }
        await #expect(throws: SourceFailure(SourceSync.alreadyReplied)) {
            _ = try await sync.sendReply("Thanks", to: ReviewID(rawValue: "review-1"))
        }
        #expect(posts(transport).isEmpty)
        #expect(try await review(sync)?.state == .needsReply)
    }

    @Test(arguments: [
        (403, "This key is not allowed to reply to reviews. Create a key with a role that can, then connect it again."),
        (409, "App Store Connect did not accept this reply."),
        (422, "App Store Connect did not accept this reply."),
        (429, "App Store Connect is limiting requests. Try again later."),
        (500, "The reply may not have been sent. Sync and check the review before sending it again.")
    ])
    func aRefusedReplyReadsAsOneSentenceAndIsNotRetried(status: Int, sentence: String) async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport, script: transport)
        transport.enqueue(
            path: Self.path, status: status, body: ASCFixtures.errorBody(status: "\(status)", code: "SOME_CODE")
        )
        do {
            _ = try await sync.sendReply("Thanks", to: Self.waiting)
            Issue.record("the reply should have failed")
        } catch let failure as SourceFailure {
            #expect(failure.message == sentence)
            #expect(!failure.message.contains(ASCFixtures.errorDetail))
        }
        #expect(posts(transport).count == 1)
        #expect(try await review(sync)?.state == .needsReply)
    }

    @Test func aReviewThatIsGoneAndAnUnknownOutcomeSaySo() async throws {
        let transport = ScriptedTransport()
        let sync = try await synced(transport, script: transport)
        transport.enqueue(path: Self.path, status: 404, body: ASCFixtures.errorBody(status: "404", code: "NOT_FOUND"))
        await #expect(throws: ReplyError.unknownReview) { _ = try await sync.sendReply("Thanks", to: Self.waiting) }
        // A request that may or may not have arrived is never reported as plainly failed.
        for error in [SourceError.offline, .transport(code: -1005)] {
            #expect(SourceSync.replyFailure(error, asc) as? SourceFailure == SourceFailure(SourceSync.replyUnconfirmed))
        }
        #expect(SourceSync.replyFailure(ReplyError.readOnly, asc) as? ReplyError == .readOnly)
    }

    @Test func aSyncThatStartedBeforeTheReplyDoesNotBringTheReviewBackAsWaiting() async throws {
        let transport = HoldingTransport()
        let sync = try await synced(transport, script: transport.inner)
        // The second sync reads the reviews before the reply exists and finishes after it.
        scriptSync(transport.inner)
        transport.hold(path: Support.reviews(app[0]))
        let refresh = Task { try await sync.refresh() }
        #expect(await Support.eventually { transport.isHolding })
        accept(transport.inner)
        _ = try await sync.sendReply("Thanks", to: Self.waiting)
        transport.release()
        try await refresh.value
        #expect(try await review(sync)?.reply?.text == "Thanks")
        #expect(try await review(sync)?.state == .replied)

        // Once the source shows the reply, its own text and date are used.
        scriptSync(transport.inner, replied: [0, 1])
        try await sync.refresh()
        #expect(try await review(sync)?.reply?.text == "Thank you, reader 0.")
        scriptSync(transport.inner, replied: [1])
        try await sync.refresh()
        #expect(try await review(sync)?.state == .needsReply)
    }

    @Test func twoRepliesToOneReviewAreNeverOnTheirWayTogether() async throws {
        let transport = HoldingTransport()
        let sync = try await synced(transport, script: transport.inner)
        accept(transport.inner)
        transport.hold(path: Self.path)
        let first = Task { try await sync.sendReply("First", to: Self.waiting) }
        #expect(await Support.eventually { transport.isHolding })
        await #expect(throws: SourceFailure(SourceSync.replyInProgress)) {
            _ = try await sync.sendReply("Second", to: Self.waiting)
        }
        transport.release()
        #expect(try await first.value.reply?.text == "First")
        #expect(posts(transport.inner).count == 1)
    }

    @Test func aDisconnectWhileAReplyIsOnItsWayBringsNothingBack() async throws {
        let transport = HoldingTransport()
        let sync = try await synced(transport, script: transport.inner)
        accept(transport.inner)
        transport.hold(path: Self.path)
        let sending = Task { try await sync.sendReply("Thanks", to: Self.waiting) }
        #expect(await Support.eventually { transport.isHolding })
        try await sync.disconnect(asc)
        transport.release()
        // It did go out, so the caller hears that; the store stays empty.
        #expect(try await sending.value.state == .replied)
        #expect(try await sync.store.reviews(ReviewQuery(store: .all, view: .all)).isEmpty)
    }
}
