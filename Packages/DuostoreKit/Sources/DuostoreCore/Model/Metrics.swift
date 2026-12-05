import Foundation

public struct Money: Hashable, Sendable {
    public let amount: Decimal
    public let currencyCode: String

    public init(amount: Decimal, currencyCode: String) {
        self.amount = amount
        self.currencyCode = currencyCode
    }
}

public struct DayValue: Hashable, Sendable {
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

public struct KPI: Equatable, Sendable {
    public let title: String
    public let value: Availability<String>
    public let delta: Delta?
    public let sub: String
    public let spark: [DayValue]
    public let provenance: Provenance

    public init(
        title: String,
        value: Availability<String>,
        delta: Delta?,
        sub: String,
        spark: [DayValue],
        provenance: Provenance
    ) {
        self.title = title
        self.value = value
        self.delta = delta
        self.sub = sub
        self.spark = spark
        self.provenance = provenance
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
