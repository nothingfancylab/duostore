import DuostoreCore

/// The `R` shortcut on All reviews (`AppModel.requestReplyToFirstReview()`).
public extension ReviewsModel {
    /// Opens the composer on the first review in the list that can take a reply here, keeping any
    /// draft typed before. Returns false when the list is not loaded or has no such review.
    @discardableResult
    func composeFirstReview() -> Bool {
        guard case let .loaded(list) = reviews,
              let first = list.first(where: { $0.reply == nil || app.canEditReplies })
        else { return false }
        _ = draft(for: first)
        composing = first.id
        return true
    }
}
