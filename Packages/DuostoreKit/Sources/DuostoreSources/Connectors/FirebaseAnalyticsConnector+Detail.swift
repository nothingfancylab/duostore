import DuostoreCore
import Foundation

/// Firebase Analytics' second read: distinct users and crashes per range, revenue, events and retention. Each of the
/// four is read on its own; one that Google refuses or that cannot be read is empty and says so in its state.
/// The client is called directly, since a 400 here says nothing about the Property ID.
extension FirebaseAnalyticsConnector {
    static let revenueCurrency = "USD"
    /// The first sessions retention covers, in days before today, so that day 7 is over for the newest of them. Days
    /// are UTC here and the property's own at Google, so just after midnight UTC it can still be running west of UTC;
    /// the next sync corrects that.
    static let cohortDaysAgo = (first: 35, last: 8)

    /// Never a rolling metric such as `active28DayUsers`: beside one, and without `date`, Google works every metric
    /// of the report out per day and adds the days up. The 7 and 28 days are ranges of their own instead.
    static let windowMetrics = ["activeUsers", "crashAffectedUsers"]
    static let revenueMetrics = ["totalRevenue", "purchaseRevenue", "totalAdRevenue"]

    /// A range of the report with its first and last day.
    private struct AskedRange {
        let name: String
        let first: Date
        let last: Date
    }

    func detail() async throws -> FirebaseDetail {
        let now = now(), today = UTCDays.start(of: now), yesterday = today.addingTimeInterval(-86400)
        // On the 1st "this month" has no day yet, so it is not asked for.
        let ranges = DateRangePreset.allCases.compactMap { preset -> AskedRange? in
            let days = LiveStore.DayRanges(preset, now: now).current
            guard let first = days.first, let last = days.last else { return nil }
            return AskedRange(name: preset.argumentName, first: first, last: last)
        }
        var detail = FirebaseDetail(lastDay: yesterday)
        let (windowsState, windows) = try await softRead { try await self.windows(ranges, through: yesterday) }
        detail.windowsState = windowsState
        detail.windows = windows ?? []
        let (revenueState, revenue) = try await softRead { try await self.revenue(through: yesterday) }
        detail.revenueState = revenueState
        detail.revenue = (revenue?.rows ?? []).compactMap(Self.revenueRow)
        detail.currency = revenue.map { $0.currency ?? Self.revenueCurrency }
        let (eventsState, events) = try await softRead { try await self.events(ranges) }
        detail.eventsState = eventsState
        detail.events = events ?? []
        let (retentionState, retention) = try await softRead { try await self.retention(today: today) }
        detail.retentionState = retentionState
        detail.retention = retention ?? []
        return detail
    }

    /// Per range, and for the last 28 days, one report by stream and one of the whole property: distinct users cannot
    /// be added up.
    private func windows(_ ranges: [AskedRange], through last: Date) async throws -> [AnalyticsWindow] {
        let month = AskedRange(name: "28D", first: last.addingTimeInterval(-86400 * 27), last: last)
        var reports: [String: [GoogleAnalyticsClient.Report]] = [:]
        for range in ranges + [month] {
            for dimensions in [["streamId"], []] {
                try await reports[range.name, default: []].append(client.report(
                    property: propertyID, start: Self.dayText(range.first), end: Self.dayText(range.last),
                    dimensions: dimensions, metrics: Self.windowMetrics, optional: "crashFreeUsersRate"
                ))
            }
        }
        // Every stream that one of the reports has, so that a range nobody used keeps its other days.
        let streams = Set(reports.values.flatMap { $0[0].rows.map(\.dimensions[0]) }).sorted()
        return ranges.flatMap { range in
            (streams + [nil]).map { streamID in
                let own = { (name: String) in Self.row(of: streamID, in: reports[name] ?? []) }
                let row = own(range.name)
                return AnalyticsWindow(
                    range: range.name, lastDay: range.last, streamID: streamID, users: row?.metrics[0],
                    users7Day: own(DateRangePreset.last7Days.argumentName)?.metrics[0],
                    users28Day: own(month.name)?.metrics[0],
                    crashAffected: row?.metrics[1], crashFree: row?.optional
                )
            }
        }
    }

    /// The row of a stream, or of the property when `streamID` is nil, in a range's two reports. Google gives none
    /// when nobody was active, which is a row of zeros here, and none for a small group it withholds; then it says
    /// that it may have, and there is no row here either.
    private static func row(
        of streamID: String?, in reports: [GoogleAnalyticsClient.Report]
    ) -> GoogleAnalyticsClient.Row? {
        guard let report = streamID == nil ? reports.last : reports.first else { return nil }
        return report.rows.first { $0.dimensions.first == streamID }
            ?? (report.isThresholded ? nil : .init(dimensions: [], metrics: windowMetrics.map { _ in 0 }))
    }

    private func revenue(through last: Date) async throws -> GoogleAnalyticsClient.Report {
        let first = last.addingTimeInterval(-86400 * Double(Self.dayCount - 1))
        return try await client.report(
            property: propertyID, start: Self.dayText(first), end: Self.dayText(last),
            dimensions: ["date", "streamId"], metrics: Self.revenueMetrics, currency: Self.revenueCurrency
        )
    }

    private static func revenueRow(_ row: GoogleAnalyticsClient.Row) -> AnalyticsRevenueRow? {
        guard let day = day(row.dimensions[0]) else { return nil }
        return AnalyticsRevenueRow(day: day, streamID: row.dimensions[1], total: row.metrics[0],
                                   purchases: row.metrics[1], ads: row.metrics[2])
    }

    private func events(_ ranges: [AskedRange]) async throws -> [AnalyticsEventRow] {
        var events: [AnalyticsEventRow] = []
        for range in ranges {
            let report = try await client.report(
                property: propertyID, start: Self.dayText(range.first), end: Self.dayText(range.last),
                dimensions: ["streamId", "eventName"], metrics: ["eventCount", "activeUsers"]
            )
            events += report.rows.map { row in
                AnalyticsEventRow(range: range.name, lastDay: range.last, streamID: row.dimensions[0],
                                  name: row.dimensions[1], count: row.metrics[0], users: row.metrics[1])
            }
        }
        return events
    }

    /// By stream, then of the whole property. Google does not say whether a cohort may be split by stream; when it
    /// answers that it may not (400), the property's own is all there is.
    private func retention(today: Date) async throws -> [AnalyticsRetention] {
        let first = today.addingTimeInterval(-86400 * Double(Self.cohortDaysAgo.first))
        let last = today.addingTimeInterval(-86400 * Double(Self.cohortDaysAgo.last))
        let cohort = { (dimensions: [String]) in
            try await client.cohort(property: propertyID, first: Self.dayText(first), last: Self.dayText(last),
                                    dimensions: ["cohort", "cohortNthDay"] + dimensions)
        }
        let retention = { (stream: String?, rows: [GoogleAnalyticsClient.Row], isThresholded: Bool) in
            // A day none of them came back on has no row, and neither has one that Google withheld.
            let users = { (day: String) -> Double? in
                rows.first { $0.dimensions[1] == day }?.metrics[0] ?? (isThresholded ? nil : 0)
            }
            let newUsers = users("0000")
            return AnalyticsRetention(streamID: stream, newUsers: newUsers ?? 0,
                                      day1: newUsers == nil ? nil : users("0001"),
                                      day7: newUsers == nil ? nil : users("0007"), firstDay: first, lastDay: last)
        }
        var byStream = GoogleAnalyticsClient.Report()
        do {
            byStream = try await cohort(["streamId"])
        } catch SourceError.http(status: 400, _) {}
        let property = try await cohort([])
        let streams = Dictionary(grouping: byStream.rows) { $0.dimensions[2] }.sorted { $0.key < $1.key }
        return streams.map { retention($0.key, $0.value, byStream.isThresholded) }
            + (property.rows.isEmpty ? [] : [retention(nil, property.rows, property.isThresholded)])
    }
}
