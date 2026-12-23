import DuostoreCore
import Foundation

/// The Firebase Analytics report, one row per data stream. Active users (a daily average), new users and sessions
/// come from the day rows; everything else from the detail, whose sections can each be missing. Distinct users,
/// rates and retention are Google's own figures for the property or for one stream, never added up; revenue and
/// event counts are.
extension LiveStore {
    static let streamsNotRead = "Firebase Analytics could not read the property’s data streams, so no stream is "
        + "matched to an app"
    static let noDayYet = "No day of this range is over yet"
    static let streamsAddedUp = "Active users are a daily average per stream; streams are added together."
    static let revenueOverlaps = "Revenue here is what the app logged to Firebase; it overlaps the stores' and AdMob's "
        + "own figures, so never add them."
    static let crashesNeedCrashlytics = "Crash figures count only crashes that Firebase Crashlytics reports to Google "
        + "Analytics; an app without Crashlytics shows none."
    static let distinctUsersOfSeveral = "Distinct users of several streams cannot be added up; see each stream's row."
    static let eventUsersOfSeveral = "An event's distinct users cannot be added up across streams; choose an app and a "
        + "store to see them."
    static let smallGroupsLeftOut = "Google Analytics left out some user or retention figures; it does not give very "
        + "small groups."
    static let retentionOfPropertyOnly = "Google Analytics gave retention for the whole property only."

    /// Whose distinct users, rates and retention a set of figures gives.
    private enum Audience {
        /// The whole property; `hasApp` when a stream of it is an app.
        case property(hasApp: Bool)
        case stream(StreamUsage)
        /// Streams a filter keeps, for which Google has no figure of its own.
        case several
    }

    /// The detail's sections for one report, each with why it has no value. The default is a report whose filters
    /// keep no stream.
    private struct Sections {
        var windows: Availability<[AnalyticsWindow]> = .notAvailable(from: .firebaseAnalytics)
        var revenue: Availability<[AnalyticsRevenueRow]> = .notAvailable(from: .firebaseAnalytics)
        var events: Availability<[AnalyticsEventRow]> = .notAvailable(from: .firebaseAnalytics)
        var retention: Availability<[AnalyticsRetention]> = .notAvailable(from: .firebaseAnalytics)
        var currency = FirebaseAnalyticsConnector.revenueCurrency
    }

    func firebaseReport(
        _ data: FirebaseAnalyticsData, _ snapshot: SourceSnapshot, _ query: SourceReportQuery
    ) -> SourceReport {
        let days = DayRanges(query.effectiveRange, now: query.now).current
        let kept = (data.streams ?? Self.streamsFromRows(data.days)).map { usage($0, data, days: days) }.filter {
            Self.keeps(query, store: Self.reportStore(ofPlatform: $0.platform), app: $0.app)
        }
        let isEmpty = Self.keepsNothing(query, rowCount: kept.count)
        let asOf = Self.lastDay(data.days.map(\.day), snapshot)
        let readDays = Self.readDays(days, through: asOf)
        let sections = isEmpty ? Sections() : Self.sections(data.detail, query, days)
        let audience: Audience = if query.app == nil, query.store == nil {
            .property(hasApp: kept.contains { Self.reportStore(ofPlatform: $0.platform) != nil })
        } else {
            kept.count == 1 ? .stream(kept[0]) : .several
        }
        let ids = Set(kept.map(\.streamID))
        let users = usageFigures(isEmpty ? nil : kept, data.days, days, readDays: readDays)
        let revenue = revenueFigures(sections, ids, readDays)
        let breakdown = query.breakdown.map { Self.eventBreakdown($0, sections.events, ids) }
        return SourceReport(
            source: .firebaseAnalytics, query: query, scope: .perStream, asOf: asOf,
            figures: users.figures + Self.audienceFigures(audience, sections) + revenue.figures,
            daily: users.daily + revenue.daily,
            rows: kept.map { usage in
                DuostoreCore.ReportRow(
                    app: usage.app, sourceID: usage.streamID, name: usage.name,
                    store: Self.reportStore(ofPlatform: usage.platform),
                    figures: usageFigures([usage], data.days, days, readDays: readDays).figures
                        + Self.audienceFigures(.stream(usage), sections)
                        + revenueFigures(sections, [usage.streamID], readDays).figures
                )
            },
            notes: [Self.streamsAddedUp, Self.revenueOverlaps] + (data.streams == nil ? [Self.streamsNotRead] : [])
                + (isEmpty ? [] : detailNotes(data.detail, sections, audience, kept)
                    + (breakdown.map { Self.eventNotes($0, data.detail) } ?? [])),
            breakdown: breakdown
        )
    }

    // MARK: - The detail

    /// The rows of the range asked for. The windows and the events are of ranges that end on the last day of the
    /// sync, so they wait for the next one when the report's range ends on another.
    private static func sections(
        _ detail: FirebaseDetail?, _ query: SourceReportQuery, _ days: [Date]
    ) -> Sections {
        let absent = Availability<FirebaseDetail>.notAvailable(from: .firebaseAnalytics)
        let read = { (state: KeyPath<FirebaseDetail, ReadState>) -> Availability<FirebaseDetail> in
            guard let detail else { return .waiting(waitingForNextSync) }
            return detail[keyPath: state] == .loaded ? .value(detail) : absent
        }
        let readForRange = { (state: KeyPath<FirebaseDetail, ReadState>) -> Availability<FirebaseDetail> in
            guard let last = days.last else { return read(state).flatMap { _ in .waiting(noDayYet) } }
            return read(state).flatMap { $0.lastDay == last ? .value($0) : .waiting(waitingForNextSync) }
        }
        let range = query.effectiveRange.argumentName, shown = Set(days)
        return Sections(
            windows: readForRange(\.windowsState).map { $0.windows.filter { $0.range == range } },
            revenue: read(\.revenueState).map { $0.revenue.filter { shown.contains($0.day) } },
            events: readForRange(\.eventsState).map { $0.events.filter { $0.range == range } },
            retention: read(\.retentionState).map(\.retention),
            currency: detail?.currency ?? FirebaseAnalyticsConnector.revenueCurrency
        )
    }

    /// The audience's own row; not available when Google gave none, never zero.
    private static func own<Row>(
        _ rows: Availability<[Row]>, _ audience: Audience, _ streamID: (Row) -> String?
    ) -> Availability<Row> {
        rows.flatMap { rows in
            let row: Row? = switch audience {
            case .property: rows.first { streamID($0) == nil }
            case let .stream(stream): rows.first { streamID($0) == stream.streamID }
            case .several: nil
            }
            return row.map { .value($0) } ?? .notAvailable(from: .firebaseAnalytics)
        }
    }

    // MARK: - Notes

    /// Why a section other than the events is missing, and what the figures of the others leave out.
    private func detailNotes(
        _ detail: FirebaseDetail?, _ sections: Sections, _ audience: Audience, _ kept: [StreamUsage]
    ) -> [String] {
        var notes = [
            Self.stateNote(detail?.windowsState, "user and crash figures"),
            Self.stateNote(detail?.revenueState, "revenue"),
            Self.stateNote(detail?.retentionState, "retention")
        ].compactMap(\.self)
        // Everyone whose own figures the report asks for.
        var audiences = kept.map { Audience.stream($0) }, isSeveral = false
        if case .several = audience { isSeveral = true } else { audiences.append(audience) }
        var hasOwnFigures = false, isLeftOut = false
        if case .value = sections.windows {
            hasOwnFigures = true
            notes.append(Self.crashesNeedCrashlytics)
            isLeftOut = audiences.contains { audience in
                guard case let .value(own) = Self.own(sections.windows, audience, \.streamID) else { return true }
                return own.users == nil || own.users7Day == nil || own.users28Day == nil
            }
        }
        if case let .value(retention) = sections.retention {
            hasOwnFigures = true
            isLeftOut = isLeftOut || audiences.contains { audience in
                guard case let .value(own) = Self.own(sections.retention, audience, \.streamID) else { return false }
                return own.day1 == nil || own.day7 == nil
            }
            if !retention.isEmpty, retention.allSatisfy({ $0.streamID == nil }) {
                notes.append(Self.retentionOfPropertyOnly)
            }
        }
        if isLeftOut { notes.append(Self.smallGroupsLeftOut) }
        if isSeveral, hasOwnFigures { notes.append(Self.distinctUsersOfSeveral) }
        if case .value = sections.revenue, let note = Self.unlistedNote(unlisted(sections.currency)) {
            notes.append(note)
        }
        return notes
    }

    /// Why there are no events, or why some have no users.
    private static func eventNotes(_ table: BreakdownTable, _ detail: FirebaseDetail?) -> [String] {
        let isAddedUp = table.rows.contains { row in
            row.figures.contains { $0.value == .notAvailable(from: .firebaseAnalytics) }
        }
        return [stateNote(detail?.eventsState, "events"), isAddedUp ? eventUsersOfSeveral : nil].compactMap(\.self)
    }

    private static func stateNote(_ state: ReadState?, _ section: String) -> String? {
        switch state {
        case .loaded, nil: nil
        case .notAllowed: "Google Analytics did not let Duostore read \(section)."
        case .unreadable: "Google Analytics' \(section) could not be read this time. Duostore tries again at the "
            + "next sync."
        }
    }

    // MARK: - Figures

    /// The users of `streams`, with their series over `readDays`; not available when `streams` is nil (filters
    /// that keep no stream). A stream's active users are the mean of its daily active users; the total adds the
    /// streams' means together, and the daily series adds the streams' days.
    private func usageFigures(
        _ streams: [StreamUsage]?, _ rows: [AnalyticsUsersRow], _ days: [Date], readDays: [Date]
    ) -> Figures {
        let absent = Availability<Double>.notAvailable(from: .firebaseAnalytics)
        var values = (active: absent, new: absent, sessions: absent)
        var series = (active: [DayValue](), new: [DayValue](), sessions: [DayValue]())
        if let streams {
            let ids = Set(streams.map(\.streamID)), byDay = Dictionary(grouping: rows, by: \.day)
            let daily = { (value: (AnalyticsUsersRow) -> Double) in
                readDays.map { day in
                    let kept = (byDay[day] ?? []).filter { ids.contains($0.streamID) }
                    return DayValue(day: day, value: kept.reduce(0) { $0 + value($1) })
                }
            }
            // On the 1st "this month" has no day yet: a mean of no days is not zero users.
            values = (days.isEmpty ? .waiting(Self.noDayYet)
                : .value(streams.reduce(0) { $0 + ($1.averageActiveUsers ?? 0) }),
                .value(streams.reduce(0) { $0 + $1.newUsers }),
                .value(streams.reduce(0) { $0 + $1.sessions }))
            series = (daily(\.activeUsers), daily(\.newUsers), daily(\.sessions))
        }
        return Figures(
            figures: [
                ReportFigure(id: "activeUsers", title: "Active users", unit: .count, value: values.active),
                ReportFigure(id: "newUsers", title: "New users", unit: .count, value: values.new),
                ReportFigure(id: "sessions", title: "Sessions", unit: .count, value: values.sessions)
            ],
            daily: [ReportSeries(figureID: "activeUsers", days: series.active),
                    ReportSeries(figureID: "newUsers", days: series.new),
                    ReportSeries(figureID: "sessions", days: series.sessions)]
        )
    }

    /// Distinct users, crashes and retention. Crash figures without an app are left out: Crashlytics is for apps.
    private static func audienceFigures(_ audience: Audience, _ sections: Sections) -> [ReportFigure] {
        let absent = Availability<Double>.notAvailable(from: .firebaseAnalytics)
        let window = own(sections.windows, audience, \.streamID)
        let retention = own(sections.retention, audience, \.streamID)
        let given = { (figure: KeyPath<AnalyticsWindow, Double?>) in
            window.flatMap { $0[keyPath: figure].map { .value($0) } ?? absent }
        }
        var crashFree = given(\.crashFree)
        var crashAffected = given(\.crashAffected)
        let hasApp = switch audience {
        case let .property(hasApp): hasApp
        case let .stream(stream): reportStore(ofPlatform: stream.platform) != nil
        case .several: true
        }
        if !hasApp {
            crashFree = absent
            crashAffected = absent
        }
        let share = { (users: KeyPath<AnalyticsRetention, Double?>) in
            retention.flatMap { cohort in
                guard cohort.newUsers > 0, let active = cohort[keyPath: users] else { return absent }
                return .value(active / cohort.newUsers)
            }
        }
        return [
            ReportFigure(id: "users", title: "Users", unit: .count, value: given(\.users)),
            ReportFigure(id: "users7Day", title: "Users, last 7 days", unit: .count, value: given(\.users7Day)),
            ReportFigure(id: "users28Day", title: "Users, last 28 days", unit: .count,
                         value: given(\.users28Day)),
            ReportFigure(id: "crashFreeUsers", title: "Crash-free users", unit: .fraction, value: crashFree),
            ReportFigure(id: "crashAffectedUsers", title: "Users with a crash", unit: .count, value: crashAffected),
            ReportFigure(id: "retentionDay1", title: "Day 1 retention", unit: .fraction, value: share(\.day1)),
            ReportFigure(id: "retentionDay7", title: "Day 7 retention", unit: .fraction, value: share(\.day7))
        ]
    }

    /// The revenue of the streams `ids`, with its series over `readDays`.
    private func revenueFigures(_ sections: Sections, _ ids: Set<String>, _ readDays: [Date]) -> Figures {
        let kept = sections.revenue.map { $0.filter { ids.contains($0.streamID) } }
        let part = { (id: String, title: String, amount: KeyPath<AnalyticsRevenueRow, Double>) in
            let money = { (rows: [AnalyticsRevenueRow]) in
                let sum = rows.reduce(Decimal(0)) { $0 + Decimal($1[keyPath: amount]) }
                return self.reportMoney(sum, sections.currency, from: .firebaseAnalytics)
            }
            var value = kept.map { _ in 0.0 }, original: Money?, days: [DayValue] = []
            if case let .value(rows) = kept {
                (value, original) = money(rows)
                let byDay = Dictionary(grouping: rows, by: \.day)
                // Without a rate no day has a value.
                days = readDays.compactMap { day in
                    guard case let .value(sum) = money(byDay[day] ?? []).0 else { return nil }
                    return DayValue(day: day, value: sum)
                }
            }
            return (figure: ReportFigure(id: id, title: title, unit: .money, value: value,
                                         currency: self.displayCurrency, original: original),
                    series: ReportSeries(figureID: id, days: days))
        }
        let parts = [part("revenue", "Revenue", \.total), part("purchaseRevenue", "Purchase revenue", \.purchases),
                     part("adRevenue", "Ad revenue", \.ads)]
        return Figures(figures: parts.map(\.figure), daily: parts.map(\.series))
    }

    // MARK: - Events

    /// The events of the streams `ids`, most frequent first. An event's users are given only when one stream has it.
    private static func eventBreakdown(
        _ breakdown: ReportBreakdown, _ events: Availability<[AnalyticsEventRow]>, _ ids: Set<String>
    ) -> BreakdownTable {
        guard case let .value(events) = events else {
            return BreakdownTable(breakdown, unread: events.map { _ in 0 })
        }
        let byName = Dictionary(grouping: events.filter { ids.contains($0.streamID) }, by: \.name)
        let counted = byName.map { name, rows in
            let count: Double = rows.reduce(0) { $0 + $1.count }
            let users: Availability<Double> = rows.count == 1
                ? .value(rows[0].users) : .notAvailable(from: .firebaseAnalytics)
            let row = BreakdownRow(key: name, label: name.isEmpty ? unknownLabel : name, figures: [
                ReportFigure(id: "eventCount", title: "Events", unit: .count, value: .value(count)),
                ReportFigure(id: "users", title: "Users", unit: .count, value: users)
            ])
            return (row: row, count: count)
        }
        let sorted = counted.sorted { $0.count != $1.count ? $0.count > $1.count : $0.row.key < $1.row.key }
        return BreakdownTable(breakdown, sorted: sorted.map(\.row))
    }
}
