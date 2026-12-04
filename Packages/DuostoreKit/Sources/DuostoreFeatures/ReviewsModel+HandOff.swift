import DuostoreCore

/// The All reviews hand-off from Product detail and the palette (`AppModel.openReviews(for:)`).
public extension ReviewsModel {
    /// A one-shot `app.pendingReviews` (Product detail, palette) counts as the filters until it is
    /// taken, so taking it does not restart the screen's task; only the model that loads consumes it.
    var loadKey: LoadKey {
        let pending = app.pendingReviews
        let waiting = pending?.showsWaiting == true
        return LoadKey(
            revision: app.dataRevision, store: app.storeFilter, view: waiting ? .needsReply : view,
            app: pending?.app ?? appFilter, language: waiting ? nil : language
        )
    }

    /// Takes `app.pendingReviews` into the filters. `load()` calls it for a new screen; a showing
    /// screen calls it when `app.reviewsHandOff` changes. Filters that already match keep the key, so
    /// nothing reloads; otherwise the same model loads once and keeps its drafts.
    func takeHandOff() {
        guard let pending = app.pendingReviews else { return }
        app.pendingReviews = nil
        if appFilter != pending.app {
            appFilter = pending.app
        }
        if pending.showsWaiting, view != .needsReply {
            view = .needsReply
        }
        if pending.showsWaiting, language != nil {
            language = nil
        }
    }
}
