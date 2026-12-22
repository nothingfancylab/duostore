import Foundation

public struct Money: Hashable, Sendable {
    public let amount: Decimal
    public let currencyCode: String

    public init(amount: Decimal, currencyCode: String) {
        self.amount = amount
        self.currencyCode = currencyCode
    }
}

public struct DayValue: Hashable, Codable, Sendable {
    public let day: Date
    public let value: Double

    public init(day: Date, value: Double) {
        self.day = day
        self.value = value
    }
}

/// A value that may be missing because its source is not connected or has not synced yet.
public enum Availability<Value: Sendable>: Sendable {
    case value(Value)
    case notConnected(SourceKind)
    case waiting(String)
    /// The connected source does not give this value.
    case notAvailable(from: SourceKind)
}

extension Availability: Equatable where Value: Equatable {}

/// Relative change between two periods.
public struct Delta: Hashable, Sendable {
    /// `(current - previous) / |previous|`; nil when previous is 0 or a value is not finite.
    public let fraction: Double?

    public init(current: Double, previous: Double) {
        guard current.isFinite, previous.isFinite, previous != 0 else {
            fraction = nil
            return
        }
        let result = (current - previous) / abs(previous)
        fraction = result.isFinite ? result : nil
    }
}

/// The stores and sources a figure draws on.
public struct Coverage: Hashable, Sendable {
    public let stores: [Store]
    public let sources: [SourceKind]

    public init(stores: [Store], sources: [SourceKind]) {
        self.stores = stores
        self.sources = sources
    }

    public static let none = Coverage(stores: [], sources: [])
}

/// An estimated amount shown beside a figure and never added into it.
public struct KPIExtra: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case googlePlaySales, ads
    }

    public let kind: Kind
    /// The formatted amount: "$2.50".
    public let amount: String

    public init(_ kind: Kind, amount: String) {
        self.kind = kind
        self.amount = amount
    }

    /// Its own short line on a tile: "+ Google Play ≈ $2.50 before fees".
    /// Net revenue is after store fees and Google Play's estimate is not, so the line says so.
    public var line: String {
        switch kind {
        case .googlePlaySales: "+ Google Play ≈ \(amount) before fees"
        case .ads: "+ Ads ≈ \(amount)"
        }
    }

    /// In a sentence: "+ $2.50 Google Play sales (estimated)".
    public var phrase: String {
        switch kind {
        case .googlePlaySales: "+ \(amount) Google Play sales (estimated)"
        case .ads: "+ \(amount) ads (estimated)"
        }
    }
}

public struct KPI: Equatable, Sendable {
    public let title: String
    public let value: Availability<String>
    public let delta: Delta?
    public let sub: String
    public let extras: [KPIExtra]
    public let spark: [DayValue]
    public let provenance: Provenance
    public let covers: Coverage

    public init(
        title: String,
        value: Availability<String>,
        delta: Delta?,
        sub: String,
        extras: [KPIExtra] = [],
        spark: [DayValue],
        provenance: Provenance,
        covers: Coverage = .none
    ) {
        self.title = title
        self.value = value
        self.delta = delta
        self.sub = sub
        self.extras = extras
        self.spark = spark
        self.provenance = provenance
        self.covers = covers
    }

    /// The sub line and the extras as one text: "Proceeds after store fees · + $2.50 Google Play sales (estimated)".
    public var note: String {
        ([sub] + extras.map(\.phrase)).filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// The currency amounts are shown in, and the day of the exchange rates they were converted with.
public struct CurrencyInfo: Equatable, Sendable {
    /// A three-letter code such as "USD".
    public let display: String
    /// The UTC start of the day the rates are for; nil until rates were fetched, or when nothing is converted.
    public let ratesDate: Date?

    public init(display: String, ratesDate: Date?) {
        self.display = display
        self.ratesDate = ratesDate
    }
}
