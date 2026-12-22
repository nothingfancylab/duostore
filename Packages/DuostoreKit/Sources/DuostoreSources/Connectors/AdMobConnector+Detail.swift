import DuostoreCore
import Foundation

/// AdMob's detail: the estimates with clicks and requests per country, and per ad unit and format. A read that
/// AdMob refuses or cuts leaves the earnings as they are and says so in the detail's state.
extension AdMobConnector {
    /// Both reports or neither: one split beside a missing one would read as an account without ad units.
    func detail(_ account: AdMobClient.Account) async throws -> AdMobDetail {
        let (state, reports) = try await softRead {
            let countries = try await detailRows(account, .country, keptIn: adCountryDays)
            let units = try await detailRows(account, .adUnit, keptIn: adUnitDays)
            return (countries, units)
        }
        guard let (countries, units) = reports else {
            return AdMobDetail(state: state, countries: [], units: [], unitNames: [])
        }
        let (_, names) = try await softRead { try await client.adUnits(publisherID: account.publisherID) }
        return AdMobDetail(state: state, countries: countries, units: units, unitNames: names ?? [])
    }

    private func detailRows(
        _ account: AdMobClient.Account, _ dimension: AdMobClient.DetailDimension,
        keptIn cache: DayCache<AdMobDetailRow>
    ) async throws -> [AdMobDetailRow] {
        try await rows(account, keptIn: cache, rangeDays: Self.detailRangeDays, day: \.day) { start, end in
            try await client.detailReport(publisherID: account.publisherID, dimension, start: start, end: end)
        }
    }
}
