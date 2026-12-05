import Foundation
import os

/// The European Central Bank's public reference rates, fetched at most once every 12 hours, also across
/// launches: the rates and their fetch time are kept in the stored snapshots. The request is a plain GET with
/// no header but `Accept`: nothing about the person or the account is sent. A failed fetch keeps the last
/// good rates and is tried again on the next call.
public actor ExchangeRates {
    /// The bank publishes once per working day, about 16:00 CET.
    public static let maxAge: TimeInterval = 12 * 60 * 60
    static let url = URL(string: "https://www.ecb.europa.eu/stats/eurofxref/eurofxref-daily.xml")

    private let transport: any HTTPTransport
    private let now: @Sendable () -> Date
    private var latest: CurrencyRates?
    private var fetchedAt: Date?
    private let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "rates")

    public init(transport: any HTTPTransport, now: @escaping @Sendable () -> Date) {
        self.transport = transport
        self.now = now
    }

    /// The last good rates, fetched first when there are none or they are 12 hours old.
    public func current() async -> CurrencyRates? {
        if let fetchedAt, now().timeIntervalSince(fetchedAt) < Self.maxAge {
            return latest
        }
        do {
            latest = try await fetch()
            fetchedAt = now()
            log.info("rates: fetched")
        } catch {
            // The case only: no status text or body reaches the log.
            log.error("rates: fetch failed (\(String(describing: type(of: error)), privacy: .public))")
        }
        return latest
    }

    /// The last good rates and when they were fetched; nil before a fetch succeeded.
    public func stored() -> StoredRates? {
        guard let latest, let fetchedAt else { return nil }
        return StoredRates(rates: latest, fetchedAt: fetchedAt)
    }

    /// Starts from rates an earlier launch fetched, unless newer ones are in hand.
    public func restore(_ stored: StoredRates) {
        guard stored.fetchedAt > fetchedAt ?? .distantPast else { return }
        latest = stored.rates
        fetchedAt = stored.fetchedAt
    }

    private func fetch() async throws -> CurrencyRates {
        guard let url = Self.url else { throw SourceError.badResponse }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = "GET"
        request.setValue("application/xml", forHTTPHeaderField: "Accept")
        let (data, response) = try await transport.send(request)
        guard response.statusCode == 200 else { throw SourceError.http(status: response.statusCode, code: nil) }
        return try ECBRatesParser.parse(data)
    }
}
