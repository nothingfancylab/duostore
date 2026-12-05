import DuostoreCore
import Foundation
import Observation

/// The text of one reply being written, its limits and sending. Shared by Overview and Reviews.
@MainActor
@Observable
public final class ReplyDraft {
    /// Google Play rejects replies longer than about this many characters.
    public static let playLimit = Store.googlePlayReplyLimit

    public let review: Review
    public var text = ""
    public private(set) var isSending = false
    /// A plain sentence describing the last failed send; nil after a success or before any send.
    public private(set) var error: String?
    /// Filled by `loadSavedReplies()`.
    public private(set) var savedReplies: [SavedReply] = []
    /// A short line for the saved-reply menu when the last `loadSavedReplies()` failed; nil otherwise.
    public private(set) var savedRepliesFailure: String?
    /// Sample data: nothing is sent to a store, and the note says so.
    public let isSampleData: Bool

    @ObservationIgnored private let reviews: any ReviewsRepository

    public init(review: Review, reviews: any ReviewsRepository, isSampleData: Bool = false) {
        self.review = review
        self.reviews = reviews
        self.isSampleData = isSampleData
    }

    public static let sampleNote = "Sample data: this reply is not sent to a store."
    /// The last thing read before a reply goes to the App Store.
    public static let liveAppStoreNote =
        "Posted publicly on the App Store in your name. It can take up to 24 hours to show; change it later in App Store Connect."
    /// The last thing read before a reply goes to Google Play, after the length limit.
    public static let liveGooglePlayNote = "Posted publicly on Google Play in your name; change it later in Play Console."

    private var isPlay: Bool {
        review.store == .googlePlay
    }

    /// The text the store receives: the repository trims leading and trailing whitespace.
    private var trimmed: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Google Play: "12 / 350"; App Store: nil. Counts characters (grapheme clusters) of the trimmed text.
    public var counter: String? {
        guard isPlay else { return nil }
        return "\(Format.count(Double(trimmed.count))) / \(Format.count(Double(Self.playLimit)))"
    }

    /// Google Play and the trimmed text is longer than 350 characters.
    public var isOverLimit: Bool {
        isPlay && trimmed.count > Self.playLimit
    }

    public var canSend: Bool {
        !trimmed.isEmpty && !isOverLimit && !isSending
    }

    public var note: String {
        let limit = "Google Play rejects replies longer than about \(Self.playLimit) characters."
        if isSampleData {
            return isPlay ? "\(limit) \(Self.sampleNote)" : "One reply per review. \(Self.sampleNote)"
        }
        return isPlay ? "\(limit) \(Self.liveGooglePlayNote)" : Self.liveAppStoreNote
    }

    /// Replaces the text with a saved reply.
    public func insert(_ saved: SavedReply) {
        text = saved.text
        error = nil
    }

    /// Loads the saved replies for the "Insert saved reply" menu. A failure empties the list and sets
    /// `savedRepliesFailure`, so the menu can say so instead of looking empty.
    public func loadSavedReplies() async {
        let reviews = reviews
        let result: Result<[SavedReply], any Error>
        do {
            result = try await .success(reviews.savedReplies())
        } catch {
            result = .failure(error)
        }
        guard !Task.isCancelled else { return }
        switch result {
        case let .success(loaded):
            savedReplies = loaded
            savedRepliesFailure = nil
        case let .failure(error):
            savedReplies = []
            savedRepliesFailure = error is CancellationError
                ? nil : FailureText.sentence(for: error, while: .savedReplies)
        }
    }

    /// Sends the reply. Returns the updated review, or nil with `error` set when it failed.
    public func send() async -> Review? {
        guard !isSending else { return nil }
        isSending = true
        error = nil
        defer { isSending = false }
        let reviews = reviews
        let id = review.id
        let text = text
        do {
            return try await reviews.sendReply(text, to: id)
        } catch is CancellationError {
            return nil
        } catch {
            self.error = Self.message(for: error)
            return nil
        }
    }

    static func message(for error: any Error) -> String {
        if let failure = error as? SourceFailure {
            return failure.message
        }
        return switch error as? ReplyError {
        case .empty: "Write a reply first."
        case .tooLong: "This reply is longer than Google Play allows."
        case .unknownReview: "This review is no longer available."
        case .readOnly: "Duostore cannot reply on this store yet. Reply in the store's own console."
        case nil: "The reply could not be sent. Try again."
        }
    }
}
