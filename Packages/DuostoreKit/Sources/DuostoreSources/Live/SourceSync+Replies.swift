import DuostoreCore
import Foundation

/// The reviews of the connected sources: reads come from the store, a reply goes to the source.
struct LiveReviews: ReviewsRepository {
    let sync: SourceSync

    func reviews(_ query: ReviewQuery) async throws -> [Review] {
        try await sync.store.reviews(query)
    }

    func reviewFacets(_ query: ReviewQuery) async throws -> ReviewFacets {
        try await sync.store.reviewFacets(query)
    }

    func needsReplyCount(_ store: StoreFilter) async throws -> Int {
        try await sync.store.needsReplyCount(store)
    }

    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        try await sync.sendReply(text, to: id)
    }

    func savedReplies() async throws -> [SavedReply] {
        try await sync.store.savedReplies()
    }
}

extension SourceSync {
    static let alreadyReplied = "This review already has a reply. Change it in the store's own console."
    static let replyInProgress = "A reply to this review is already being sent."
    static let replyUnconfirmed =
        "The reply may not have been sent. Sync and check the review before sending it again."

    /// Posts a reply to a review that waits for one. Nothing is sent for empty text, an unknown
    /// review, a review that has a reply, or while another reply to it is on its way. The request is
    /// made once; when its outcome is not known the sentence says so instead of "failed".
    func sendReply(_ text: String, to id: ReviewID) async throws -> Review {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ReplyError.empty }
        guard let found = await store.located(id), let connection = connections[found.kind] else {
            throw ReplyError.unknownReview
        }
        guard found.review.state == .needsReply else { throw SourceFailure(Self.alreadyReplied) }
        if found.review.store == .googlePlay, trimmed.count > Store.googlePlayReplyLimit {
            throw ReplyError.tooLong(limit: Store.googlePlayReplyLimit)
        }
        guard sendingReplies.insert(id).inserted else { throw SourceFailure(Self.replyInProgress) }
        defer { sendingReplies.remove(id) }
        do {
            try await connection.connector.reply(trimmed, toReview: id.rawValue)
        } catch {
            throw Self.replyFailure(error, found.kind)
        }
        let reply = ReviewReply(text: trimmed, date: now(), viaMCP: false)
        let recorded = await store.recordReply(reply, to: id, kind: found.kind, generation: connection.generation)
        emit()
        if let recorded {
            // Kept, so the review does not show as waiting again after a relaunch.
            await persist(found.kind)
            return recorded
        }
        // Sent, but the source was disconnected meanwhile: the caller still learns it went out.
        var review = found.review
        review.reply = reply
        review.state = .replied
        return review
    }

    /// What the person reads when a reply did not go through. Never a response detail.
    static func replyFailure(_ error: any Error, _ kind: SourceKind) -> any Error {
        guard let source = error as? SourceError else { return error }
        switch source {
        case .forbidden where kind == .googlePlay:
            return SourceFailure(
                "This service account is not allowed to reply to reviews. Give it the Reply to reviews permission "
                    + "in Play Console › Users and permissions."
            )
        case .forbidden:
            return SourceFailure(
                "This key is not allowed to reply to reviews. Create a key with a role that can, then connect it again."
            )
        case .http(status: 404, _):
            return ReplyError.unknownReview
        case .http(status: 400 ..< 500, _):
            return SourceFailure("\(kind.displayName) did not accept this reply.")
        case .offline, .transport, .http, .badResponse:
            // The request may have arrived: never reported as plainly failed.
            return SourceFailure(replyUnconfirmed)
        default:
            return SourceFailure(source.sentence(for: kind))
        }
    }
}
