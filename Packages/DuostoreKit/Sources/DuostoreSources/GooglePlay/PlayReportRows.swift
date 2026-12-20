import DuostoreCore
import Foundation

/// Google Play report lines as sales entries, for the apps whose package names were entered, summed per day,
/// app, country and currency. Columns are found by name; Google's documentation gives the names, and a file
/// without them is `unreadable`. A line whose date or amount does not read is skipped; a file where no line of
/// the apps reads is `unreadable`.
enum PlayReportRows {
    static let unreadable = SourceFailure(
        "Duostore could not read Google Play’s report files: their columns are not the ones it knows. "
            + "Reviews still sync."
    )

    /// Earnings report lines: every transaction (charges, Google's fee, taxes, refunds and their fee refunds),
    /// so the sum is what Google pays. Amounts are in the merchant currency. A charge counts one unit and a
    /// charge refund takes one away.
    static func earnings(_ table: PlayReportTable, packages: Set<String>) throws -> [SalesEntry] {
        let package = try column(table, ["Package ID", "Product id"])
        let date = try column(table, ["Transaction Date"])
        let amount = try column(table, ["Amount (Merchant Currency)"])
        let currency = try column(table, ["Merchant Currency"])
        let type = try column(table, ["Transaction Type"])
        let country = try column(table, ["Buyer Country"])
        var sum = Summer()
        for row in table.rows {
            guard let app = table.value(package, in: row), packages.contains(app) else { continue }
            guard let day = table.value(date, in: row).flatMap(Self.day),
                  let money = table.value(amount, in: row).flatMap(Self.amount),
                  let code = table.value(currency, in: row), !code.isEmpty
            else {
                sum.skipped += 1
                continue
            }
            let units: Decimal = switch table.value(type, in: row)?.lowercased() {
            case "charge": 1
            case "charge refund": -1
            default: 0
            }
            sum.add(SalesEntry(day: day, app: AppID(rawValue: app), country: table.value(country, in: row) ?? "",
                               kind: .purchase, units: units, proceeds: money, currency: code))
        }
        return try sum.checkedEntries()
    }

    /// Estimated sales report lines: the item price (before tax and Google's fee) of each charged order, in
    /// the buyer's currency, on days after `after`. Orders in any other state (refunded, for one) count nothing.
    static func estimate(_ table: PlayReportTable, packages: Set<String>, after: Date?) throws -> [SalesEntry] {
        let package = try column(table, ["Package ID", "Product ID"])
        let date = try column(table, ["Order Charged Date"])
        let price = try column(table, ["Item Price"])
        let currency = try column(table, ["Currency of Sale"])
        let status = try column(table, ["Financial Status"])
        let country = try column(table, ["Country of Buyer"])
        var sum = Summer()
        for row in table.rows {
            guard table.value(status, in: row)?.lowercased() == "charged",
                  let app = table.value(package, in: row), packages.contains(app) else { continue }
            guard let day = table.value(date, in: row).flatMap(Self.day),
                  let money = table.value(price, in: row).flatMap(Self.amount),
                  let code = table.value(currency, in: row), !code.isEmpty
            else {
                sum.skipped += 1
                continue
            }
            guard after.map({ day > $0 }) ?? true else { continue }
            sum.add(SalesEntry(day: day, app: AppID(rawValue: app), country: table.value(country, in: row) ?? "",
                               kind: .purchase, units: 1, proceeds: money, currency: code))
        }
        return try sum.checkedEntries()
    }

    /// "2026-11-03", "Nov 3, 2026" or "November 3, 2026" to the start of that day in UTC.
    static func day(_ text: String) -> Date? {
        if let iso = ASCAnalyticsFile.isoDay(text) {
            return iso
        }
        for format in ["MMM d, yyyy", "MMMM d, yyyy"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = format
            if let date = formatter.date(from: text) {
                return UTCDays.start(of: date)
            }
        }
        return nil
    }

    /// "1,234.50" or "-0.30"; nil for anything that is not a plain decimal amount.
    static func amount(_ text: String) -> Decimal? {
        let plain = text.replacingOccurrences(of: ",", with: "")
        guard !plain.isEmpty, plain.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) else { return nil }
        return Decimal(string: plain, locale: Locale(identifier: "en_US_POSIX"))
    }

    /// The first of `names` the file has.
    private static func column(_ table: PlayReportTable, _ names: [String]) throws -> String {
        guard let name = names.first(where: table.has) else { throw unreadable }
        return name
    }

    /// Entries summed per day, app, country and currency, in the order they first appear.
    private struct Summer {
        private var order: [String] = []
        private var summed: [String: SalesEntry] = [:]
        /// Lines of the apps whose date or amount did not read.
        var skipped = 0

        /// When no line of the apps read, the file's dates or amounts are not in a form Duostore knows: that is
        /// `unreadable`, never zero.
        func checkedEntries() throws -> [SalesEntry] {
            guard skipped == 0 || !order.isEmpty else { throw PlayReportRows.unreadable }
            return order.compactMap { summed[$0] }
        }

        mutating func add(_ entry: SalesEntry) {
            let key = [String(entry.day.timeIntervalSince1970), entry.app.rawValue, entry.country, entry.currency]
                .joined(separator: "\t")
            if summed[key] == nil {
                order.append(key)
                summed[key] = entry
            } else {
                summed[key]?.units += entry.units
                summed[key]?.proceeds += entry.proceeds
            }
        }
    }
}
