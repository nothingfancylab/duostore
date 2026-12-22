import DuostoreCore
import Foundation

/// The Firebase Analytics report. As in a live one, distinct users, crashes and retention are the property's own or
/// one stream's, never added up; the property's are invented a little below the sum of its streams, since some
/// people use two.
extension DemoWorld {
    static let streamsAddedUp = "Active users are a daily average per stream; streams are added together."
    static let firebaseRevenueOverlaps = "Revenue here is what the app logged to Firebase; it overlaps the stores' and "
        + "AdMob's own figures, so never add them."
    static let crashesNeedCrashlytics = "Crash figures count only crashes that Firebase Crashlytics reports to Google "
        + "Analytics; an app without Crashlytics shows none."
    static let distinctUsersOfSeveral = "Distinct users of several streams cannot be added up; see each stream's row."
    static let eventUsersOfSeveral = "An event's distinct users cannot be added up across streams; choose an app and a "
        + "store to see them."

    /// One stream's distinct users, crashes and cohort.
    private struct Audience {
        var users = 0.0
        var users7Day = 0.0
        var users28Day = 0.0
        var crashAffected = 0.0
        var newUsers = 0.0
        var day1 = 0.0
        var day7 = 0.0

        /// The property's own figures over `streams`.
        init(property streams: [Audience]) {
            let distinct = { (value: KeyPath<Audience, Double>) in
                let values = streams.map { $0[keyPath: value] }
                return max(values.max() ?? 0, (values.reduce(0, +) * 0.94).rounded())
            }
            (users, users7Day, users28Day) = (distinct(\.users), distinct(\.users7Day), distinct(\.users28Day))
            (crashAffected, newUsers) = (distinct(\.crashAffected), distinct(\.newUsers))
            (day1, day7) = (distinct(\.day1), distinct(\.day7))
        }

        init(_ row: AdRow, _ range: Range<Int>, crashShare: Double, day1Share: Double, day7Share: Double) {
            // Everyone new in those days, and an average day's returning users.
            let distinct = { (days: Range<Int>) in
                let new = days.reduce(0) { $0 + row.newUsers[$1] }
                let returning = days.reduce(0) { $0 + row.activeUsers[$1] - row.newUsers[$1] }
                return new + (returning / Double(max(days.count, 1))).rounded()
            }
            let end = range.upperBound
            users = distinct(range)
            users7Day = distinct(max(0, end - 7) ..< end)
            users28Day = distinct(max(0, end - 28) ..< end)
            crashAffected = (users * crashShare).rounded()
            newUsers = (max(0, end - 35) ..< max(0, end - 7)).reduce(0) { $0 + row.newUsers[$1] }
            day1 = (newUsers * day1Share).rounded()
            day7 = (newUsers * day7Share).rounded()
        }
    }

    /// A stream with what the AdMob report does not share: its audience over the range and its revenue in cents.
    private struct Stream {
        let row: AdRow
        let audience: Audience
        let purchaseCents: [Double]
        let adCents: [Double]
    }

    private static func stream(_ row: AdRow, _ range: Range<Int>) -> Stream {
        var generator = SeededGenerator(seed: seed("\(row.sourceID)-detail"))
        let audience = Audience(row, range, crashShare: generator.between(0.002, 0.015),
                                day1Share: generator.between(0.22, 0.4), day7Share: generator.between(0.08, 0.18))
        let purchaseRate = generator.between(0.8, 4), adRate = generator.between(0.3, 1.5)
        return Stream(row: row, audience: audience,
                      purchaseCents: row.activeUsers.map { ($0 * purchaseRate).rounded() },
                      adCents: row.activeUsers.map { ($0 * adRate).rounded() })
    }

    /// One row per data stream over the range; active users are the mean of a stream's days, streams are added.
    func firebaseReport(_ query: SourceReportQuery, _ window: DayWindow) -> SourceReport {
        let range = window.current
        let rows = kept(adRows(prefix: "firebase"), query), streams = rows.map { Self.stream($0, range) }
        let isEmpty = keepsNothing(rows, query), isSeveral = rows.count > 1
        let isFiltered = query.app != nil || query.store != nil
        let missing: Availability<Double>? = missingFirebase(isEmpty)
        let audience = isFiltered ? (isSeveral ? nil : streams.first?.audience)
            : Audience(property: streams.map(\.audience))
        var notes = [Self.streamsAddedUp, Self.firebaseRevenueOverlaps]
        if missing == nil {
            notes.append(Self.crashesNeedCrashlytics)
            if isFiltered, isSeveral { notes.append(Self.distinctUsersOfSeveral) }
            if query.breakdown != nil, isSeveral { notes.append(Self.eventUsersOfSeveral) }
        }
        return SourceReport(
            source: .firebaseAnalytics, query: query, scope: .perStream,
            asOf: storeDataWaiting ? nil : days.last,
            figures: firebaseFigures(streams, audience, range, missing: missing),
            daily: missing == nil ? firebaseSeries(streams, range) : [],
            rows: streams.map { stream in
                ReportRow(app: stream.row.app, sourceID: stream.row.sourceID, name: stream.row.name,
                          store: stream.row.store,
                          figures: firebaseFigures([stream], stream.audience, range, missing: missing))
            },
            notes: notes,
            breakdown: query.breakdown.map { breakdown in
                missingFirebase(isEmpty).map { BreakdownTable(breakdown, unread: $0) }
                    ?? Self.eventBreakdown(breakdown, streams, range)
            }
        )
    }

    /// Why nothing in the report has a value; nil when it has.
    private func missingFirebase<Value>(_ isEmpty: Bool) -> Availability<Value>? {
        if isEmpty { return .notAvailable(from: .firebaseAnalytics) }
        return storeDataWaiting ? .waiting(Self.reportWaitingNote) : nil
    }

    /// Every figure in the offer's order. Without an `audience` its figures are not available; with `missing` none
    /// has a value.
    private func firebaseFigures(
        _ streams: [Stream], _ audience: Audience?, _ range: Range<Int>, missing: Availability<Double>?
    ) -> [ReportFigure] {
        let absent = Availability<Double>.notAvailable(from: .firebaseAnalytics)
        let sum = { (values: [Double]) in range.reduce(0) { $0 + values[$1] } }
        let total = { (value: (Stream) -> Double) in missing ?? .value(streams.reduce(0) { $0 + value($1) }) }
        let own = { (value: (Audience) -> Double) in missing ?? audience.map { .value(value($0)) } ?? absent }
        let share = { (id: String, title: String, value: (Audience) -> Double) in
            ReportFigure(id: id, title: title, unit: .fraction, value: own(value))
        }
        return [
            countFigure("activeUsers", "Active users", total { sum($0.row.activeUsers) / Double(max(range.count, 1)) }),
            countFigure("newUsers", "New users", total { sum($0.row.newUsers) }),
            countFigure("sessions", "Sessions", total { sum($0.row.sessions) }),
            countFigure("users", "Users", own(\.users)),
            countFigure("users7Day", "Users, last 7 days", own(\.users7Day)),
            countFigure("users28Day", "Users, last 28 days", own(\.users28Day)),
            share("crashFreeUsers", "Crash-free users") { 1 - $0.crashAffected / max($0.users, 1) },
            countFigure("crashAffectedUsers", "Users with a crash", own(\.crashAffected)),
            share("retentionDay1", "Day 1 retention") { $0.day1 / max($0.newUsers, 1) },
            share("retentionDay7", "Day 7 retention") { $0.day7 / max($0.newUsers, 1) },
            moneyFigure("revenue", "Revenue", total { (sum($0.purchaseCents) + sum($0.adCents)) / 100 }),
            moneyFigure("purchaseRevenue", "Purchase revenue", total { sum($0.purchaseCents) / 100 }),
            moneyFigure("adRevenue", "Ad revenue", total { sum($0.adCents) / 100 })
        ]
    }

    private func firebaseSeries(_ streams: [Stream], _ range: Range<Int>) -> [ReportSeries] {
        let rows = streams.map(\.row)
        let money = { (id: String, cents: (Stream, Int) -> Double) in
            series(id, range.map { day in streams.reduce(0) { $0 + cents($1, day) } / 100 }, range)
        }
        return [
            series("activeUsers", total(rows, \.activeUsers, range), range),
            series("newUsers", total(rows, \.newUsers, range), range),
            series("sessions", total(rows, \.sessions, range), range),
            money("revenue") { $0.purchaseCents[$1] + $0.adCents[$1] },
            money("purchaseRevenue") { $0.purchaseCents[$1] },
            money("adRevenue") { $0.adCents[$1] }
        ]
    }

    // MARK: - Events

    private struct Event {
        let name: String
        let count: Double
        /// Nil for several streams, whose users cannot be added up.
        let users: Double?
    }

    /// The streams' events, most frequent first; an event's users only when there is one stream.
    private static func eventBreakdown(
        _ breakdown: ReportBreakdown, _ streams: [Stream], _ range: Range<Int>
    ) -> BreakdownTable {
        let sum = { (value: (Stream) -> [Double]) in
            streams.reduce(0) { total, stream in total + range.reduce(0) { $0 + value(stream)[$1] } }
        }
        let sessions = sum(\.row.sessions), new = sum(\.row.newUsers)
        let purchases = (sum(\.purchaseCents) / 499).rounded()
        let users = streams.count == 1 ? streams[0].audience.users : nil
        let events = [
            Event(name: "screen_view", count: (sessions * 4.3).rounded(), users: users.map { ($0 * 0.99).rounded() }),
            Event(name: "user_engagement", count: (sessions * 2.7).rounded(),
                  users: users.map { ($0 * 0.96).rounded() }),
            Event(name: "session_start", count: sessions, users: users),
            Event(name: "first_open", count: new, users: users.map { _ in new }),
            Event(name: "in_app_purchase", count: purchases, users: users.map { _ in (purchases * 0.9).rounded() })
        ]
        return BreakdownTable(breakdown, sorted: events.sorted { $0.count > $1.count }.map { event in
            BreakdownRow(key: event.name, label: event.name, figures: [
                ReportFigure(id: "eventCount", title: "Events", unit: .count, value: .value(event.count)),
                ReportFigure(id: "users", title: "Users", unit: .count,
                             value: event.users.map { .value($0) } ?? .notAvailable(from: .firebaseAnalytics))
            ])
        })
    }
}
