import DuostoreCore

/// The `R` shortcut on All reviews (`AppModel.requestReplyToFirstReview()`).
public extension ReviewsModel {
    /// Opens the composer on the first review in the list, keeping any draft typed before. Returns
    /// false when the list is not loaded or is empty.
    @discardableResult
    func composeFirstReview() -> Bool {
        guard case let .loaded(list) = reviews, let first = list.first else { return false }
        _ = draft(for: first)
        composing = first.id
        return true
    }
}
