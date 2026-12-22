import DuostoreCore
import Foundation

/// Google Play's installs, ratings and crash counts for its report. Installs are the demo's downloads; the rest is
/// invented from them. As in a live report they end some days before the money, the rating is one app's own, and a
/// breakdown splits each count by fixed shares, so its rows add up to the totals.
extension DemoWorld {
    static let playDaysNotPosted = "Google Play has not posted these days yet"
    private static let playVersionsOfOneApp = "Version codes belong to one app; choose one with appId for the version "
        + "breakdown."
    /// How many days the installs are behind.
    private static let playDaysLate = 4

    private static let installCounts = [
        ("installs", "Installs"), ("uninstalls", "Uninstalls"), ("userInstalls", "User installs"),
        ("activeDevices", "Active devices")
    ]
    private static let crashCounts = [("crashes", "Crashes"), ("anrs", "ANRs")]

    /// One part of every count, and how far its rating is from the overall one.
    private struct PlayPart {
        let key: String
        let label: String
        let share: Double
        var ratingOffset = 0.0
    }

    /// Largest first. The shares of a list add up to 1.
    private static let playCountries = [
        PlayPart(key: "US", label: "United States", share: 0.34, ratingOffset: 0.06),
        PlayPart(key: "BR", label: "Brazil", share: 0.26, ratingOffset: -0.12),
        PlayPart(key: "DE", label: "Germany", share: 0.22, ratingOffset: 0.02),
        PlayPart(key: "JP", label: "Japan", share: 0.18, ratingOffset: -0.05)
    ]
    private static let playVersions = [
        PlayPart(key: "212", label: "212", share: 0.68), PlayPart(key: "211", label: "211", share: 0.22),
        PlayPart(key: "204", label: "204", share: 0.1)
    ]

    /// The report's statistics for some apps.
    struct PlayStats {
        let figures: [ReportFigure]
        let daily: [ReportSeries]
        let notes: [String]
        let breakdown: BreakdownTable?
    }

    /// For the apps `kept`; not available when it is nil.
    func playStats(_ kept: [DemoApp]?, _ window: DayWindow, _ breakdown: ReportBreakdown? = nil) -> PlayStats {
        let end = days.count - Self.playDaysLate
        let posted = window.current.clamped(to: 0 ..< end)
        let apps = kept ?? [], all = Self.installCounts + Self.crashCounts
        let counts = apps.map(playCounts)
        var daily: [String: [Int]] = [:], total: [String: Int] = [:]
        for (id, _) in all {
            let values = posted.map { day in counts.reduce(0) { $0 + ($1[id]?[day] ?? 0) } }
            daily[id] = values
            total[id] = id == "activeDevices" ? values.last ?? 0 : values.reduce(0, +)
        }
        let missing: Availability<Double>? = missingPlayStats(kept, posted)
        let figure = { (id: String, title: String) in
            countFigure(id, title, missing ?? .value(Double(total[id] ?? 0)))
        }
        // One app's newest rating, whatever the range.
        let hundredths = apps.count == 1 ? ratingHundredths(apps[0], .only(.googlePlay), at: end - 1) : nil
        let rating = hundredths.map { Double($0) / 100 }
        let isRead = kept != nil && !storeDataWaiting
        // Two apps' version codes have nothing to do with each other.
        let mixesVersions = breakdown == .version && apps.count > 1
        let readNote = "Installs are read through \(Self.dayText(days[end - 1])); Google posts them 3 to 7 days late."
        return PlayStats(
            figures: Self.installCounts.map(figure) + [Self.ratingFigure(rating, missing: isRead ? nil : missing)]
                + Self.crashCounts.map(figure),
            daily: missing != nil ? [] : all.map { id, _ in
                ReportSeries(figureID: id, days: spark(daily[id] ?? [], posted))
            },
            notes: (isRead ? [readNote] : []) + (mixesVersions ? [Self.playVersionsOfOneApp] : []),
            breakdown: breakdown.map { breakdown in
                if mixesVersions { return BreakdownTable(breakdown, unread: .notAvailable(from: .googlePlay)) }
                return missingPlayStats(kept, posted).map { BreakdownTable(breakdown, unread: $0) }
                    ?? playBreakdown(breakdown, total, rating)
            }
        )
    }

    /// Why the counts have no value; nil when they have.
    private func missingPlayStats<Value>(_ kept: [DemoApp]?, _ posted: Range<Int>) -> Availability<Value>? {
        if kept == nil { return .notAvailable(from: .googlePlay) }
        if storeDataWaiting { return .waiting(Self.reportWaitingNote) }
        return posted.isEmpty ? .waiting(Self.playDaysNotPosted) : nil
    }

    /// Every count of one app per world day. Active devices grow by each day's installs less its uninstalls.
    private func playCounts(_ app: DemoApp) -> [String: [Int]] {
        var generator = SeededGenerator(seed: Self.seed("play-stats-\(app.summary.id.rawValue)"))
        let uninstallShare = generator.between(0.35, 0.6), userShare = generator.between(0.86, 0.95)
        let crashShare = generator.between(0.0004, 0.0015), anrShare = generator.between(0.0001, 0.0004)
        let share = { (values: [Int], share: Double) in values.map { Int((Double($0) * share).rounded()) } }
        let installs = daily([app], .only(.googlePlay), \.downloads, days.indices)
        let uninstalls = share(installs, uninstallShare)
        var devices = Int(Double(installs.first ?? 0) * generator.between(40, 80))
        let active = zip(installs, uninstalls).map { installed, removed in
            devices += installed - removed
            return devices
        }
        return ["installs": installs, "uninstalls": uninstalls, "userInstalls": share(installs, userShare),
                "activeDevices": active, "crashes": share(active, crashShare), "anrs": share(active, anrShare)]
    }

    private func playBreakdown(
        _ breakdown: ReportBreakdown, _ total: [String: Int], _ rating: Double?
    ) -> BreakdownTable {
        let parts = breakdown == .country ? Self.playCountries : Self.playVersions
        let split = total.mapValues { Self.split($0, by: parts.map(\.share)) }
        return BreakdownTable(breakdown, sorted: parts.enumerated().map { index, part in
            let figure = { (id: String, title: String) in
                countFigure(id, title, .value(Double(split[id]?[index] ?? 0)))
            }
            let extra = breakdown == .country
                ? [Self.ratingFigure(rating.map { min(5, $0 + part.ratingOffset) })]
                : Self.crashCounts.map(figure)
            return BreakdownRow(key: part.key, label: part.label, figures: Self.installCounts.map(figure) + extra)
        })
    }

    private static func ratingFigure(_ rating: Double?, missing: Availability<Double>? = nil) -> ReportFigure {
        ReportFigure(id: "rating", title: "Average rating", unit: .rating,
                     value: missing ?? rating.map { .value($0) } ?? .notAvailable(from: .googlePlay))
    }

    /// "Dec 4, 2026".
    private static func dayText(_ day: Date) -> String {
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted)
        style.locale = Locale(identifier: "en_US")
        style.timeZone = .gmt
        style.calendar = UTCDays.calendar
        return day.formatted(style)
    }
}
