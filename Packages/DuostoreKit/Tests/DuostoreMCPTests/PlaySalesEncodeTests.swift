import DuostoreCore
@testable import DuostoreMCP
import Foundation
import Testing

/// Google Play's earnings and estimated sales as get_overview gives them.
struct PlaySalesEncodeTests {
    @Test func theBlockNamesTheSourceTheLastEarningsDayAndBothAmounts() throws {
        let through = try #require(UTCDays.calendar.date(from: DateComponents(year: 2026, month: 11, day: 30)))
        let block = Encode.playSales(PlaySalesOverview(
            state: .loaded, earningsThrough: through,
            earnings: .value(Money(amount: 13, currencyCode: "USD")),
            estimate: .value(Money(amount: 2.5, currencyCode: "USD"))
        ))
        #expect(block["source"] == "googlePlay")
        #expect(block["state"] == "loaded")
        #expect(block["earningsThrough"] == "2026-11-30")
        #expect(block["earnings"]?["value"]?["currency"] == "USD")
        #expect(block["estimate"]?["value"]?["amount"] != nil)
        #expect(block["estimated"] == nil)
        #expect(Encode.playSales(nil) == .null)
    }

    @Test func refusedReportsSayWhyAndHaveNoDay() {
        let block = Encode.playSales(PlaySalesOverview(
            state: .notAllowed, earningsThrough: nil, earnings: .notAvailable(from: .googlePlay),
            estimate: .notAvailable(from: .googlePlay)
        ))
        #expect(block["state"] == "notAllowed")
        #expect(block["earningsThrough"] == .null)
        #expect(block["earnings"]?["reason"] == "not_available_from_source")
    }
}
