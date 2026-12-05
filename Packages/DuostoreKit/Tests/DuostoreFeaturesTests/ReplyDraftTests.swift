import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Synchronization
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_780_000_000)

private struct SendFailure: Error {}

/// Serves the demo reviews but fails every send with `failure`.
private struct FailingReviews: ReviewsRepository {
    let inner: any ReviewsRepository
    let failure: any Error & Sendable

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        try await inner.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_: String, to _: ReviewID) async throws -> Review {
        throw failure
    }

    func savedReplies() async throws -> [SavedReply] {
        try await inner.savedReplies()
    }
}

/// Counts `sendReply` calls and holds the first one at the gate. Later calls pass straight through,
/// so a missing re-entrancy guard shows up as a second call instead of a hang.
private final class GatedSendReviews: ReviewsRepository {
    let inner: any ReviewsRepository
    let gate: Gate
    private let sends = Mutex(0)

    init(inner: any ReviewsRepository, gate: Gate) {
        self.inner = inner
        self.gate = gate
    }

    var sendCount: Int {
        sends.withLock { $0 }
    }

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        try await inner.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try await inner.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await inner.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        let count = sends.withLock { value -> Int in
            value += 1
            return value
        }
        if count == 1 {
            await gate.wait()
        }
        return try await inner.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try await inner.savedReplies()
    }
}

private func waitingReview(on store: Store) async throws -> (Review, any ReviewsRepository) {
    let reviews = Demo.repositories(.sample, now: fixedNow).reviews
    let all = try await reviews.reviews(ReviewQuery(store: .only(store), view: .needsReply))
    return try (#require(all.first), reviews)
}

@MainActor
struct ReplyDraftTests {
    @Test func playLimitIsInclusive() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: reviews)
        draft.text = String(repeating: "a", count: 350)
        #expect(draft.canSend)
        #expect(draft.counter == "350 / 350")
        #expect(!draft.isOverLimit)
        draft.text = String(repeating: "a", count: 351)
        #expect(!draft.canSend)
        #expect(draft.isOverLimit)
        #expect(draft.counter == "351 / 350")
        #expect(draft.note == "Google Play rejects replies longer than about 350 characters. "
            + "Posted publicly on Google Play in your name; change it later in Play Console.")
        #expect(!draft.note.contains("App Store"))
    }

    @Test func blankTextCannotBeSent() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: reviews)
        draft.text = ""
        #expect(!draft.canSend)
        draft.text = "  \n"
        #expect(!draft.canSend)
    }

    @Test func appStoreHasNoCounter() async throws {
        let (review, reviews) = try await waitingReview(on: .appStore)
        let draft = ReplyDraft(review: review, reviews: reviews)
        #expect(draft.counter == nil)
        draft.text = String(repeating: "a", count: 351)
        #expect(draft.canSend)
        #expect(!draft.isOverLimit)
        #expect(draft.note == ReplyDraft.liveAppStoreNote)
    }

    @Test func sendReturnsTheRepliedReview() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: reviews)
        draft.text = "Thanks for the report."
        let sent = await draft.send()
        #expect(sent?.state == .replied)
        #expect(sent?.id == review.id)
        #expect(draft.error == nil)
        #expect(!draft.isSending)
    }

    @Test func failureSetsAPlainError() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: FailingReviews(inner: reviews, failure: SendFailure()))
        draft.text = "Thanks for the report."
        let sent = await draft.send()
        #expect(sent == nil)
        #expect(draft.error == "The reply could not be sent. Try again.")
        #expect(!draft.isSending)
        #expect(draft.canSend)
    }

    @Test func aSourceFailureShowsItsOwnSentence() async throws {
        let (review, reviews) = try await waitingReview(on: .appStore)
        let failure = SourceFailure("The reply may not have been sent.")
        let draft = ReplyDraft(review: review, reviews: FailingReviews(inner: reviews, failure: failure))
        draft.text = "Thanks"
        #expect(await draft.send() == nil)
        #expect(draft.error == "The reply may not have been sent.")
    }

    @Test func replyErrorsBecomeSentences() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let cases: [(ReplyError, String)] = [
            (.empty, "Write a reply first."),
            (.tooLong(limit: 350), "This reply is longer than Google Play allows."),
            (.unknownReview, "This review is no longer available."),
            (.readOnly, "Duostore cannot reply on this store yet. Reply in the store's own console.")
        ]
        for (failure, message) in cases {
            let draft = ReplyDraft(review: review, reviews: FailingReviews(inner: reviews, failure: failure))
            draft.text = "Thanks"
            _ = await draft.send()
            #expect(draft.error == message)
        }
    }

    @Test func insertSavedReplyAndClearError() async throws {
        let (review, reviews) = try await waitingReview(on: .appStore)
        let draft = ReplyDraft(review: review, reviews: reviews)
        await draft.loadSavedReplies()
        let saved = try #require(draft.savedReplies.first)
        draft.insert(saved)
        #expect(draft.text == saved.text)
        #expect(draft.canSend)
    }

    @Test func trailingWhitespaceDoesNotCount() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: reviews)
        draft.text = String(repeating: "a", count: 350) + "\n"
        #expect(draft.counter == "350 / 350")
        #expect(!draft.isOverLimit)
        #expect(draft.canSend)
        draft.text = "  " + String(repeating: "a", count: 350) + " \n "
        #expect(!draft.isOverLimit)
    }

    @Test func clustersCountAsOneCharacter() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let draft = ReplyDraft(review: review, reviews: reviews)
        draft.text = "\u{1F44D}\u{1F3FD}"
        #expect(draft.counter == "1 / 350")
        draft.text = "e\u{0301}"
        #expect(draft.counter == "1 / 350")
        draft.text = String(repeating: "\u{1F44D}\u{1F3FD}", count: 350)
        #expect(!draft.isOverLimit)
    }

    @Test func concurrentSendsCallTheRepositoryOnce() async throws {
        let (review, reviews) = try await waitingReview(on: .googlePlay)
        let gate = Gate()
        let gated = GatedSendReviews(inner: reviews, gate: gate)
        let draft = ReplyDraft(review: review, reviews: gated)
        draft.text = "Thanks for the report."
        let first = Task { await draft.send() }
        await gate.untilEntered()
        let second = await draft.send()
        gate.open()
        let sent = await first.value
        #expect(second == nil)
        #expect(sent?.state == .replied)
        #expect(gated.sendCount == 1)
    }
}
