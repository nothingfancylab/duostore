import DuostoreCore
import Foundation

extension ASCConnector {
    static let analyticsInProgress = "Analytics reports are already being turned on."

    /// Reads Apple's analytics reports for each app that already has an ongoing report request. Never
    /// creates one. A 403 means the key's role may not read them: every app is `.notAllowed` and the sync
    /// still succeeds. A report Apple could not serve (an error status or a file that does not read) makes
    /// that app `.unreadable` and keeps what was read before. Being offline, rate limited or no longer
    /// accepted fails the sync, as for any other read.
    func analytics(apps: [ASCApp]) async throws -> [AppID: AppAnalytics] {
        let days = UTCDays.days(Self.salesDayCount, endingAt: UTCDays.start(of: now()).addingTimeInterval(-86400))
        var result: [AppID: AppAnalytics] = [:]
        for app in apps {
            try Task.checkCancellation()
            let id = AppID(rawValue: app.id)
            do {
                result[id] = try await analytics(of: app.id, days: days)
            } catch SourceError.forbidden {
                let denied = apps.map { (AppID(rawValue: $0.id), AppAnalytics(state: .notAllowed)) }
                return Dictionary(denied, uniquingKeysWith: { first, _ in first })
            } catch SourceError.http, SourceError.badResponse {
                var kept = await cached(app.id, days: days) ?? AppAnalytics(state: .unreadable)
                kept.state = .unreadable
                result[id] = kept
            }
        }
        return result
    }

    private func analytics(of app: String, days: [Date]) async throws -> AppAnalytics {
        let requests = try await client.analyticsRequests(appID: app)
        guard !requests.isEmpty else { return AppAnalytics(state: .notRequested) }
        guard let active = requests.first(where: { !$0.isStopped }) else {
            var kept = await cached(app, days: days) ?? AppAnalytics(state: .stopped)
            kept.state = .stopped
            return kept
        }
        let waiting = await AppAnalytics(state: .waiting(requested: analyticsCache.requestedDay(app: app)))
        let reports = try await client.engagementReports(requestID: active.id)
        guard !reports.isEmpty, let start = days.first else { return waiting }
        guard let report = Self.standardReport(reports) else { throw SourceError.badResponse }
        for instance in try await client.dailyInstances(reportID: report.id) where instance.processingDate >= start {
            try Task.checkCancellation()
            try await read(instance, of: app)
        }
        return await cached(app, days: days) ?? waiting
    }

    /// Reads one file unless it is held already. A file held from before page types were kept is read again,
    /// and stays as it is when Apple cannot serve it or it now has no rows.
    private func read(_ instance: ASCAnalyticsInstance, of app: String) async throws {
        let held = await analyticsCache.file(app: app, processingDate: instance.processingDate)
        if let held, held.allSatisfy({ $0.pageType != nil }) {
            return
        }
        do {
            var rows: [ASCAnalyticsRow] = []
            for segment in try await client.segments(instanceID: instance.id) {
                rows += try await ASCAnalyticsFile.rows(client.download(segment))
            }
            if held != nil, rows.isEmpty {
                return
            }
            await analyticsCache.store(rows, app: app, processingDate: instance.processingDate)
        } catch let error as SourceError where held != nil {
            switch error {
            case .forbidden, .http, .badResponse: return
            default: throw error
            }
        }
    }

    /// What was read for the app over `days`, `.loaded`; nil when no file was read yet.
    private func cached(_ app: String, days: [Date]) async -> AppAnalytics? {
        let read = await analyticsCache.rows(app: app, days: days)
        guard let last = read.lastDay else { return nil }
        return AppAnalytics(
            state: .loaded(through: last), entries: AnalyticsEntry.entries(read.rows),
            firstDay: read.firstDay ?? last, lastDay: last
        )
    }

    /// The Standard engagement report. Apple does not document its exact name; the Detailed one is named
    /// "App Store Discovery and Engagement Detailed", so the one with that stem that is not Detailed is it.
    static func standardReport(_ reports: [ASCAnalyticsReport]) -> ASCAnalyticsReport? {
        let stem = "app store discovery and engagement"
        let candidates = reports.filter { report in
            let name = report.name.lowercased()
            return name.hasPrefix(stem) && !name.contains("detailed")
        }
        return candidates.first { $0.name.lowercased() == stem + " standard" } ?? candidates.first
    }

    /// Creates an ongoing analytics report request for each of `apps` that has none or only a stopped one.
    /// Each request is sent once and never retried; returns the apps a request was created for (Apple's
    /// 409, "already exists", sends nothing more and is not counted). A 403 is the fixed sentence that the
    /// key needs the Admin role.
    public func requestAnalytics(apps: [AppID]) async throws -> [AppID] {
        guard await analyticsCache.beginRequesting() else { throw SourceFailure(Self.analyticsInProgress) }
        do {
            let created = try await createRequests(apps)
            await analyticsCache.endRequesting()
            return created
        } catch SourceError.forbidden {
            await analyticsCache.endRequesting()
            throw SourceFailure(AnalyticsState.needsAdmin)
        } catch {
            await analyticsCache.endRequesting()
            throw error
        }
    }

    private func createRequests(_ apps: [AppID]) async throws -> [AppID] {
        let today = UTCDays.start(of: now())
        var created: [AppID] = []
        for app in apps {
            try Task.checkCancellation()
            let requests = try await client.analyticsRequests(appID: app.rawValue)
            guard !requests.contains(where: { !$0.isStopped }),
                  try await client.createAnalyticsRequest(appID: app.rawValue) else { continue }
            await analyticsCache.markRequested(app: app.rawValue, day: today)
            created.append(app)
        }
        return created
    }
}
