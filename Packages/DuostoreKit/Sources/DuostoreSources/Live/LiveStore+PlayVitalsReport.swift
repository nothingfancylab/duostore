import DuostoreCore
import Foundation

/// The crash and ANR rates of the Google Play report, from the Google Play Developer Reporting API.
extension LiveStore {
    static let playVitalsNotAllowed = "To read crash and ANR rates, enable the Google Play Developer Reporting API in "
        + "the service account's Google Cloud project, and give the service account “View app information” for the "
        + "app."
    static let playVitalsUnreadable = "Google Play's crash and ANR rates could not be read this time. Duostore tries "
        + "again at the next sync."
    static let playVitalsHaveNoTotal = "Crash and ANR rates cannot be added up; see each app's row."

    /// Why some of `apps` have no rates, each reason once; empty when all were read.
    static func playVitalsNotes(_ apps: [PlayVitalsApp]) -> [String] {
        let states = Set(apps.map(\.state))
        return (states.contains(.notAllowed) ? [playVitalsNotAllowed] : [])
            + (states.contains(.unreadable) ? [playVitalsUnreadable] : [])
    }
}

/// The rates of one report's range. A rate is Google's own for one app: several apps have none together. The figure
/// is the newest 28-day rate, whatever the range; the series has each day's own.
struct PlayVitalsFigures: Sendable {
    /// Nil when the snapshot was stored before the rates were read.
    private let vitals: PlayVitals?
    private let range: Set<Date>

    init(_ snapshot: SourceSnapshot, _ range: [Date]) {
        vitals = snapshot.playVitals
        self.range = Set(range)
    }

    /// The figures of `apps`, in the offer's order; not available when it is empty.
    func figures(_ apps: [AppID]) -> [ReportFigure] {
        [figure("crashRate", "Crash rate, 28 days", apps, \.crashRate28Day),
         figure("anrRate", "ANR rate, 28 days", apps, \.anrRate28Day)]
    }

    func daily(_ apps: [AppID]) -> [ReportSeries] {
        [series("crashRate", apps, \.crashRate), series("anrRate", apps, \.anrRate)]
    }

    /// Why some of `apps` have no rate, and why several have none together.
    func notes(_ apps: [AppID]) -> [String] {
        guard let vitals else { return [] }
        let kept = vitals.apps.filter { apps.contains($0.app) }
        var notes = LiveStore.playVitalsNotes(kept)
        if kept.contains(where: { $0.state == .loaded && $0.rows.isEmpty }) {
            notes.append("Google Play gave no crash or ANR rate for \(kept.count == 1 ? "this app" : "some apps"); it "
                + "can leave out an app with too few users.")
        }
        if kept.count > 1 { notes.append(LiveStore.playVitalsHaveNoTotal) }
        return notes
    }

    /// The days of the only app of `apps`, oldest first; nil when there are several.
    private func rows(_ apps: [AppID]) -> [PlayVitalsRow]? {
        apps.count == 1 ? vitals?.apps.first { $0.app == apps[0] }?.rows : nil
    }

    private func figure(
        _ id: String, _ title: String, _ apps: [AppID], _ rate: KeyPath<PlayVitalsRow, Double?>
    ) -> ReportFigure {
        let newest = rows(apps)?.last { $0[keyPath: rate] != nil }?[keyPath: rate]
        let value: Availability<Double> = if vitals == nil, !apps.isEmpty {
            .waiting(LiveStore.waitingForNextSync)
        } else {
            newest.map { .value($0) } ?? .notAvailable(from: .googlePlay)
        }
        return ReportFigure(id: id, title: title, unit: .fraction, value: value)
    }

    /// A day without a rate is left out.
    private func series(_ id: String, _ apps: [AppID], _ rate: KeyPath<PlayVitalsRow, Double?>) -> ReportSeries {
        let shown = (rows(apps) ?? []).filter { range.contains($0.day) }
        return ReportSeries(figureID: id, days: shown.compactMap { row in
            row[keyPath: rate].map { DayValue(day: row.day, value: $0) }
        })
    }
}
