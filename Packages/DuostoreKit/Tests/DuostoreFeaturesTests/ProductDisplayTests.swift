import DuostoreCore
@testable import DuostoreFeatures
import Foundation
import Testing

struct ProductDisplayTests {
    @Test func ofPreviousText() {
        let first = FunnelStep(title: "Store page views", value: .value(100), ofPrevious: nil)
        #expect(ProductModel.ofPreviousText(first, isFirst: true) == nil)
        let later = FunnelStep(title: "Downloads", value: .value(31), ofPrevious: 0.31)
        #expect(ProductModel.ofPreviousText(later, isFirst: false) == "31% of previous")
        let decimal = FunnelStep(title: "Paid", value: .value(8), ofPrevious: 0.0796)
        #expect(ProductModel.ofPreviousText(decimal, isFirst: false) == "8% of previous")
        let tenths = FunnelStep(title: "Paid", value: .value(8), ofPrevious: 0.0751)
        #expect(ProductModel.ofPreviousText(tenths, isFirst: false) == "7.5% of previous")
        let missing = FunnelStep(title: "Paid", value: .value(0), ofPrevious: nil)
        #expect(ProductModel.ofPreviousText(missing, isFirst: false) == "—")
    }

    @Test func funnelAccessibilityLabel() {
        let step = FunnelStep(title: "Downloads", value: .value(12480), ofPrevious: 0.31)
        #expect(ProductModel.funnelLabel(step, isFirst: false) == "Downloads: 12,480, 31% of previous")
        let first = FunnelStep(title: "Store page views", value: .value(118_000), ofPrevious: nil)
        #expect(ProductModel.funnelLabel(first, isFirst: true) == "Store page views: 118,000")
        let off = FunnelStep(title: "Paid", value: .notConnected(.revenueCat), ofPrevious: nil)
        #expect(ProductModel.funnelLabel(off, isFirst: false) == "Paid: Not connected")
        let absent = FunnelStep(title: "Paid", value: .notAvailable(from: .appStoreConnect), ofPrevious: nil)
        #expect(ProductModel.funnelLabel(absent, isFirst: false) == "Paid: Not available from App Store Connect")
    }

    @Test func barFractionIsScaledToTheFirstStep() {
        #expect(ProductModel.barFraction(100, first: 100) == 1)
        #expect(ProductModel.barFraction(25, first: 100) == 0.5)
        // A tiny step keeps a visible sliver; zero draws nothing.
        #expect(ProductModel.barFraction(0.01, first: 100) == 0.04)
        #expect(ProductModel.barFraction(0, first: 100) == 0)
        #expect(ProductModel.barFraction(5, first: 0) == 0)
        #expect(ProductModel.barFraction(500, first: 100) == 1)
    }

    @Test func roasDisplay() {
        #expect(ProductModel.roasText(.value(2.314)) == "2.31×")
        #expect(ProductModel.roasText(.value(0.5)) == "0.50×")
        #expect(ProductModel.roasText(.notConnected(.googleAds)) == "Not connected")
        #expect(ProductModel.roasText(.notAvailable(from: .appStoreConnect)) == "Not available from App Store Connect")
        #expect(ProductModel.roasText(nil) == "organic")
        #expect(ProductModel.isAboveBreakEven(1) == true)
        #expect(ProductModel.isAboveBreakEven(0.99) == false)
        #expect(ProductModel.roasAccessibilityValue(1.2) == "above 1")
        #expect(ProductModel.roasAccessibilityValue(0.8) == "below 1")
    }

    @Test func topRowsByDownloads() {
        let rows = (1 ... 12).map { index in
            CountryRow(
                id: "c\(index)", country: "Country \(index)", downloads: Double(index),
                netRevenue: Money(amount: 1, currencyCode: "USD"), toPaid: 0.1
            )
        }
        let top = ProductModel.topRows(rows, showAll: false, downloads: \.downloads)
        #expect(top.map(\.id) == ["c12", "c11", "c10", "c9", "c8", "c7", "c6", "c5"])
        #expect(ProductModel.topRows(rows, showAll: true, downloads: \.downloads).count == 12)
        #expect(ProductModel.toggleTitle(total: 12, showsAll: false) == "Show all 12")
        #expect(ProductModel.toggleTitle(total: 12, showsAll: true) == "Show fewer")
        #expect(ProductModel.needsToggle(total: 8) == false)
        #expect(ProductModel.needsToggle(total: 9) == true)
    }

    @Test func countryNames() {
        #expect(ProductModel.countryName("DE") == "Germany")
        #expect(ProductModel.countryName("us") == "United States")
        #expect(ProductModel.countryName("Türkiye") == "Türkiye")
        #expect(ProductModel.countryName("United Kingdom") == "United Kingdom")
    }

    @Test func percentages() {
        #expect(ProductModel.toPaidText(0.112) == "11.2%")
        #expect(ProductModel.toPaidText(0.02) == "2.0%")
        #expect(ProductModel.isLowPaid(0.049) == true)
        #expect(ProductModel.isLowPaid(0.05) == false)
        let usd = { (amount: Decimal) in Money(amount: amount, currencyCode: "USD") }
        let paid = TrafficRow(id: "ads", source: "Apple Search Ads", downloads: 2131, netRevenue: .value(usd(1056)),
                              adSpend: .value(usd(528)), roas: .value(2), share: 0.2)
        #expect(ProductModel.trafficSentence(paid)
            == "2,131 downloads, net revenue $1,056, ad spend $528, ROAS 2.00×, above 1, 20% of downloads")
        let organic = TrafficRow(id: "s", source: "App Store search", downloads: 10, netRevenue: .value(usd(5)),
                                 adSpend: .notConnected(.appleSearchAds), roas: nil, share: 0.5)
        #expect(ProductModel.trafficSentence(organic)
            == "10 downloads, net revenue $5, ad spend not connected, ROAS organic, 50% of downloads")
        let absent = TrafficRow(id: "n", source: "Search", downloads: 10, netRevenue: .value(usd(5)),
                                adSpend: .notAvailable(from: .appStoreConnect), roas: nil, share: 0.5)
        #expect(ProductModel.trafficSentence(absent)
            ==
            "10 downloads, net revenue $5, ad spend not available from App Store Connect, ROAS organic, 50% of downloads")
        // Shown as "5.0%", so not amber; "4.9%" is.
        #expect(ProductModel.toPaidText(0.0496) == "5.0%")
        #expect(ProductModel.isLowPaid(0.0496) == false)
        #expect(ProductModel.isLowPaid(0.0494) == true)
        #expect(ProductModel.shareText(0.284) == "28%")
        #expect(ProductModel.wholeNumber(12480) == "12,480")
    }
}
