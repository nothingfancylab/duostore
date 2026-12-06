import DuostoreCore
import Foundation

/// Google Play apps' titles from their public store pages, after the sources synced: only for an app that still
/// carries its package name as its name and is not joined to an App Store app (which gives the name). One request
/// per such app per sync; a title found is kept in the Google Play snapshot, so it is never asked for again while
/// the connection lasts. A failure is never a source failure and keeps the package name.
extension SourceSync {
    func refreshPlayTitles() async {
        guard let playTitles, let generation = connections[.googlePlay]?.generation else { return }
        var found = false
        for app in await store.untitledPlayApps() {
            guard !Task.isCancelled else { break }
            guard let title = await playTitles.title(of: app.rawValue) else { continue }
            guard isCurrent(.googlePlay, generation) else { return }
            if await store.setPlayTitle(title, of: app, generation: generation) {
                found = true
            }
        }
        guard found else { return }
        emit()
        await persist(.googlePlay)
    }
}

extension LiveStore {
    /// Google Play apps named by their package name and not shown as an App Store app.
    func untitledPlayApps() -> [AppID] {
        let joined = joinedIDs
        return (snapshots[.googlePlay]?.apps ?? [])
            .filter { $0.name == $0.id.rawValue && joined[$0.id] == nil }
            .map(\.id)
    }

    /// Names a Google Play app. Ignored from a connection that was dropped meanwhile; false when nothing changed.
    func setPlayTitle(_ title: String, of app: AppID, generation: Int) -> Bool {
        guard accepts(.googlePlay, generation),
              let index = snapshots[.googlePlay]?.apps.firstIndex(where: { $0.id == app }),
              snapshots[.googlePlay]?.apps[index].name != title
        else { return false }
        snapshots[.googlePlay]?.apps[index].name = title
        return true
    }
}
