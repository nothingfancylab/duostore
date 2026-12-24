import DuostoreCore
import Foundation

/// Firebase Analytics on the screens: the release-health "Adoption" row (share of the last
/// `FirebaseAnalyticsConnector.adoptionDays` days' active users on the current and the previous version) and an
/// "Active users" line in its provenance, for an app a stream is matched to by bundle ID (App Store) or package
/// name (Google Play); and the users per stream for MCP. Daily active users are never added up across days.
extension LiveStore {
    static let usageTitle = "Adoption"
    static let waitingForUsage = "Waiting for the first Firebase Analytics sync"

    private var firebase: FirebaseAnalyticsData? {
        snapshots[.firebaseAnalytics]?.firebase
    }

    /// The connected app a stream measures: an App Store app by its bundle ID, a Google Play app by its
    /// package name (its id), as it is shown (a joined Google Play app as its App Store app). Nil for a web
    /// stream, or when no connected app matches.
    func matchedApp(_ stream: AnalyticsStream) -> AppID? {
        guard let appID = stream.appID, !appID.isEmpty else { return nil }
        switch stream.platform {
        case "iOS":
            let ids = snapshots[.appStoreConnect]?.bundleIDs ?? [:]
            return ids.filter { $0.value == appID }.keys.min { $0.rawValue < $1.rawValue }
        case "Android":
            return snapshots[.googlePlay]?.apps.first { $0.id.rawValue == appID }.map { shownID($0.id) }
        default:
            return nil
        }
    }

    /// The stream matched to `app` that the store filter shows; nil when there is none or the streams could not
    /// be read. With all stores, an app on both takes its iOS stream, since its versions are the App Store's.
    private func stream(of app: AppID, _ filter: StoreFilter) -> AnalyticsStream? {
        let matched = firebase?.streams?.filter { matchedApp($0) == app && Self.shows($0.platform, filter) } ?? []
        return matched.first { $0.platform == "iOS" } ?? matched.first
    }

    /// Every stream's users over the range the store filter shows: iOS streams with the App Store, Android
    /// streams with Google Play, web streams only with all stores. Nil until Firebase Analytics has synced.
    func usageOverview(_ query: MetricQuery) -> UsageOverview? {
        guard let data = firebase else { return nil }
        let days = DayRanges(query.range, now: query.now).current
        let streams = data.streams ?? Self.streamsFromRows(data.days)
        return UsageOverview(
            source: .firebaseAnalytics, streamsMatched: data.streams != nil,
            streams: streams.filter { Self.shows($0.platform, query.store) }.map { usage($0, data, days: days) }
        )
    }

    /// The users of the stream matched to `app` over the range; nil when there is none.
    func usage(of app: AppID, _ query: MetricQuery) -> StreamUsage? {
        guard let data = firebase, let stream = stream(of: app, query.store) else { return nil }
        return usage(stream, data, days: DayRanges(query.range, now: query.now).current)
    }

    /// The users of every stream matched to `app` that the store filter shows, iOS first: an app on both stores
    /// has two. Empty when there is none or the streams could not be read.
    func usageStreams(of app: AppID, _ query: MetricQuery) -> [StreamUsage] {
        guard let data = firebase, let streams = data.streams else { return [] }
        let days = DayRanges(query.range, now: query.now).current
        return streams
            .filter { matchedApp($0) == app && Self.shows($0.platform, query.store) }
            .sorted { ($0.platform == "iOS" ? 0 : 1, $0.id) < ($1.platform == "iOS" ? 0 : 1, $1.id) }
            .map { usage($0, data, days: days) }
    }

    func usage(_ stream: AnalyticsStream, _ data: FirebaseAnalyticsData, days: [Date]) -> StreamUsage {
        let shown = Set(days)
        let rows = data.days.filter { $0.streamID == stream.id && shown.contains($0.day) }
        let byDay = Dictionary(grouping: rows, by: \.day)
        return StreamUsage(
            streamID: stream.id, name: stream.name, platform: stream.platform, app: matchedApp(stream),
            activeUsers: days.map { day in
                DayValue(day: day, value: (byDay[day] ?? []).reduce(0) { $0 + $1.activeUsers })
            },
            newUsers: rows.reduce(0) { $0 + $1.newUsers }, sessions: rows.reduce(0) { $0 + $1.sessions }
        )
    }

    /// The streams the rows name, when the Admin API could not list them: no name, no app.
    static func streamsFromRows(_ rows: [AnalyticsUsersRow]) -> [AnalyticsStream] {
        var seen: [AnalyticsStream] = []
        for row in rows where !seen.contains(where: { $0.id == row.streamID }) {
            seen.append(AnalyticsStream(id: row.streamID, name: "", platform: row.platform, appID: nil))
        }
        return seen
    }

    private static func shows(_ platform: String, _ filter: StoreFilter) -> Bool {
        switch platform {
        case "iOS": filter.includes(.appStore)
        case "Android": filter.includes(.googlePlay)
        default: filter == .all
        }
    }

    // MARK: - Release health

    /// "Adoption" for the current and the previous version: needs Firebase Analytics until it is connected.
    func adoptionRow(_ app: AppID, _ filter: StoreFilter, current: String?, previous: String?) -> HealthRow {
        let title = Self.usageTitle
        guard snapshots[.firebaseAnalytics] != nil else {
            let missing: Availability<String> = firstSyncFractions[.firebaseAnalytics] != nil
                ? .waiting(Self.waitingForUsage) : .notConnected(.firebaseAnalytics)
            return HealthRow(title: title, current: missing, previous: missing)
        }
        let absent = Availability<String>.notAvailable(from: .firebaseAnalytics)
        guard let data = firebase, let stream = stream(of: app, filter) else {
            return HealthRow(title: title, current: absent, previous: absent)
        }
        let versions = data.versions.filter { $0.streamID == stream.id }
        let total = versions.reduce(0) { $0 + $1.activeUsers }
        func share(_ version: String?) -> Availability<String> {
            guard let version, total > 0 else { return absent }
            let users = versions.filter { $0.version == version }.reduce(0) { $0 + $1.activeUsers }
            return .value(Format.count((users / total * 100).rounded()) + "%")
        }
        return HealthRow(title: title, current: share(current), previous: share(previous))
    }

    /// The health card's lines about adoption and active users.
    func usageProvenance(_ app: AppID, _ query: MetricQuery) -> [ProvenanceRow] {
        let row = ProvenanceRow.init(label:text:)
        guard let data = firebase else {
            let text = firstSyncFractions[.firebaseAnalytics] != nil ? Self.waitingForUsage
                : "Needs Firebase Analytics"
            return [row("Adoption", text)]
        }
        guard data.streams != nil else {
            return [row("Adoption", "Firebase Analytics could not read the property’s data streams, so no stream "
                    + "is matched to this app")]
        }
        guard let stream = stream(of: app, query.store), let usage = usage(of: app, query) else {
            return [row("Adoption", "No Firebase Analytics stream of the stores shown has this app’s bundle ID "
                    + "or package name")]
        }
        let name = stream.name.isEmpty ? "stream \(stream.id)" : "stream “\(stream.name)”"
        let range = query.range.title(lastDay: UTCDays.start(of: query.now))
        let noVersion = stream.platform == "Android"
            ? "; Google Play gives no current version in this version, so the share is not shown" : ""
        var rows = [row(
            "Adoption",
            "Share of the last \(FirebaseAnalyticsConnector.adoptionDays) days’ active users on each version, "
                + "Firebase Analytics \(name); someone who updated in that time counts on both versions" + noVersion
        )]
        if let average = usage.averageActiveUsers {
            rows.append(row(
                "Active users",
                "\(range): \(Format.average(average)) a day on average, "
                    + "\(Format.count(usage.newUsers)) new users, \(Format.count(usage.sessions)) sessions"
            ))
        }
        rows.append(row("Days", "The property’s own reporting days, up to yesterday"))
        return rows
    }
}
