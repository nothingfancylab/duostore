import DuostoreCore
import Foundation

// What the Google Play Developer Reporting API is asked and answers, as far as the app uses it. Google leaves out
// fields that are zero or empty.

/// A day as Google writes it. The hours are not read, and are left out of a request for days.
struct PVDateTime: Codable {
    struct Zone: Codable {
        let id: String
    }

    let year: Int?
    let month: Int?
    let day: Int?
    let timeZone: Zone?

    /// The UTC date as a day in the only time zone Google has for daily rates.
    init(_ date: Date) {
        let parts = UTCDays.calendar.dateComponents([.year, .month, .day], from: date)
        (year, month, day) = (parts.year, parts.month, parts.day)
        timeZone = Zone(id: "America/Los_Angeles")
    }

    /// The UTC start of the date.
    func date() throws -> Date {
        let parts = DateComponents(year: year, month: month, day: day)
        guard year != nil, month != nil, day != nil, parts.isValidDate(in: UTCDays.calendar),
              let date = UTCDays.calendar.date(from: parts)
        else { throw SourceError.badResponse }
        return date
    }
}

struct PVMetricSet: Decodable {
    struct FreshnessInfo: Decodable {
        let freshnesses: [PVFreshness]?
    }

    let freshnessInfo: FreshnessInfo?
}

struct PVFreshness: Decodable {
    let aggregationPeriod: String?
    /// Exclusive: the start of the day after the newest one.
    let latestEndTime: PVDateTime?
}

struct PVQuery: Encodable {
    struct Timeline: Encodable {
        let aggregationPeriod: String
        let startTime: PVDateTime
        /// Exclusive.
        let endTime: PVDateTime
    }

    let timelineSpec: Timeline
    let metrics: [String]
    var pageToken: String?
}

struct PVPage: Decodable {
    let rows: [PVRow]?
    let nextPageToken: String?
}

struct PVMetric: Decodable {
    struct Decimal: Decodable {
        let value: String?
    }

    let metric: String?
    let decimalValue: Decimal?
}

struct PVRow: Decodable {
    let startTime: PVDateTime
    let metrics: [PVMetric]?

    /// The shares of `names` the row has. An empty or left out text is zero; one that is no number from 0 to 1 is a
    /// `badResponse`, so a percent is never taken for a share.
    func values(of names: [String]) throws -> [String: Double] {
        var values: [String: Double] = [:]
        for metric in metrics ?? [] {
            guard let name = metric.metric, names.contains(name), let decimal = metric.decimalValue else { continue }
            let text = decimal.value ?? ""
            guard let share = text.isEmpty ? 0 : Double(text), (0 ... 1).contains(share) else {
                throw SourceError.badResponse
            }
            values[name] = share
        }
        return values
    }
}
