import DuostoreCore
import Foundation

/// What a sales report line counts.
public enum SalesKind: String, Codable, Sendable, CaseIterable {
    /// A first-time download of an app, free or paid.
    case download
    case redownload
    case update
    case purchase
    case other

    /// From Apple's product type identifier.
    public init(productType: String) {
        switch productType {
        case "1", "1F", "1T", "F1", "1E", "1EP", "1EU", "1-B", "F1-B": self = .download
        case "3", "3F": self = .redownload
        case "7", "7F", "7T", "F7": self = .update
        case "FI1", "IA1", "IA1-M", "IA9", "IA9-M", "IAY", "IAY-M": self = .purchase
        default: self = .other
        }
    }
}

/// Units and proceeds of one app, day, country and kind, in one proceeds currency.
public struct SalesEntry: Equatable, Codable, Sendable {
    /// The UTC start of the report day.
    public let day: Date
    public let app: AppID
    /// Two-letter country code.
    public let country: String
    public let kind: SalesKind
    /// Net of refunds.
    public var units: Decimal
    /// Units times proceeds per unit, in `currency`.
    public var proceeds: Decimal
    public let currency: String

    public init(
        day: Date, app: AppID, country: String, kind: SalesKind, units: Decimal, proceeds: Decimal, currency: String
    ) {
        self.day = day
        self.app = app
        self.country = country
        self.kind = kind
        self.units = units
        self.proceeds = proceeds
        self.currency = currency
    }
}

/// Why sales may be missing from a snapshot.
public enum SalesState: Equatable, Codable, Sendable {
    /// No vendor number was entered, so no report was asked for.
    case noVendorNumber
    /// The key's role may not read sales reports.
    case notAllowed
    case loaded
}

extension SalesEntry {
    /// Lines that belong to one of `apps`, summed per day, app, country, kind and currency. A line
    /// belongs to the app whose id is its Apple Identifier, else to the app whose SKU is its Parent
    /// Identifier (an in-app purchase). Lines that match no app are dropped.
    static func entries(_ rows: [ASCSalesRow], apps: [ASCApp]) -> [SalesEntry] {
        let ids = Set(apps.map(\.id))
        var bySKU: [String: String] = [:]
        for app in apps {
            if let sku = app.sku, !sku.isEmpty, bySKU[sku] == nil {
                bySKU[sku] = app.id
            }
        }
        var order: [String] = []
        var summed: [String: SalesEntry] = [:]
        for row in rows {
            let owner = ids.contains(row.appleID) ? row.appleID : (row.parentID.isEmpty ? nil : bySKU[row.parentID])
            guard let owner else { continue }
            let kind = SalesKind(productType: row.productType)
            let key = [String(row.day.timeIntervalSince1970), owner, row.countryCode, kind.rawValue, row.currency]
                .joined(separator: "\t")
            let proceeds = row.units * row.proceedsPerUnit
            if summed[key] == nil {
                order.append(key)
                summed[key] = SalesEntry(day: row.day, app: AppID(rawValue: owner), country: row.countryCode,
                                         kind: kind, units: row.units, proceeds: proceeds, currency: row.currency)
            } else {
                summed[key]?.units += row.units
                summed[key]?.proceeds += proceeds
            }
        }
        return order.compactMap { summed[$0] }
    }
}
