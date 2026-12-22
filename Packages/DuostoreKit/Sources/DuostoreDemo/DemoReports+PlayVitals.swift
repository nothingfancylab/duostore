import DuostoreCore
import Foundation

/// Google Play's crash and ANR rates for its report, invented. As in a live report they are one app's own: a figure
/// is the newest 28-day rate, whatever the range, and its series has each day's rate.
extension DemoWorld {
    private static let playRatesHaveNoTotal = "Crash and ANR rates cannot be added up; see each app's row."
    /// How many days the rates are behind.
    private static let playRateDaysLate = 2

    /// The report's rates for some apps.
    struct PlayVitals {
        let figures: [ReportFigure]
        let daily: [ReportSeries]
        let notes: [String]
    }

    /// For the apps `kept`; not available when it is nil.
    func playVitals(_ kept: [DemoApp]?, _ window: DayWindow) -> PlayVitals {
        let isRead = kept != nil && !storeDataWaiting
        let app = isRead && kept?.count == 1 ? kept?.first : nil
        let missing: Availability<Double> = kept != nil && storeDataWaiting
            ? .waiting(Self.reportWaitingNote) : .notAvailable(from: .googlePlay)
        let end = days.count - Self.playRateDaysLate
        let shown = window.current.clamped(to: 0 ..< end)
        var figures: [ReportFigure] = [], daily: [ReportSeries] = []
        for (id, title, typical) in [("crashRate", "Crash rate", 0.008), ("anrRate", "ANR rate", 0.002)] {
            let rates = app.map { playRates($0, id, typical) }
            let newest = rates.map { $0[(end - 28) ..< end].reduce(0, +) / 28 }
            figures.append(ReportFigure(id: id, title: "\(title), 28 days", unit: .fraction,
                                        value: newest.map { .value($0) } ?? missing))
            daily.append(ReportSeries(figureID: id, days: rates.map { rates in
                shown.map { DayValue(day: days[$0], value: rates[$0]) }
            } ?? []))
        }
        let count = isRead ? kept?.count ?? 0 : 0
        let through = "Crash and ANR rates are Google's through \(Self.dayText(days[end - 1]))."
        return PlayVitals(figures: figures, daily: daily,
                          notes: (count > 0 ? [through] : []) + (count > 1 ? [Self.playRatesHaveNoTotal] : []))
    }

    /// One app's rate on each world day, around a level of its own.
    private func playRates(_ app: DemoApp, _ id: String, _ typical: Double) -> [Double] {
        var generator = SeededGenerator(seed: Self.seed("play-\(id)-\(app.summary.id.rawValue)"))
        let level = typical * generator.between(0.5, 1.5)
        return days.map { _ in level * generator.between(0.7, 1.3) }
    }
}
