import DuostoreCore
@testable import DuostoreFeatures
import Foundation
import Testing

struct ProductDisplayTests {
    @Test func ofPreviousText() {
        let first = FunnelStep(title: "Product page views", value: .value(100), ofPrevious: nil)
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

    @Test func theCountriesCardSaysWhyItIsEmpty() {
        func note(_ downloads: Availability<Double>) -> String {
            ProductModel.countriesNote(Self.snapshot(downloads: downloads))
        }
        #expect(note(.value(0)) == "No downloads or revenue in this range.")
        // Downloads without rows: the amounts, and so the rows, wait for exchange rates.
        #expect(note(.value(4)) == "Waiting for exchange rates.")
        #expect(note(.notAvailable(from: .googlePlay)) == "Not available from Google Play")
        #expect(note(.waiting("Waiting for reports")) == "Waiting for reports")
    }

    @Test func trafficFillsTheSpaceBesideATallColumn() {
        #expect(!ProductModel.trafficGoesUnderFunnel(nil))
        #expect(!ProductModel.trafficGoesUnderFunnel(Self.snapshot()))
        #expect(ProductModel.trafficGoesUnderFunnel(Self.snapshot(ads: AdRevenue(
            earnings: .value(Money(amount: 1, currencyCode: "USD")), impressions: 3
        ))))
        #expect(ProductModel.trafficGoesUnderFunnel(Self.snapshot(usage: [StreamUsage(
            streamID: "1", name: "Kiln", platform: "iOS", app: nil, activeUsers: [], newUsers: 0, sessions: 0
        )])))
    }

    private static func snapshot(
        downloads: Availability<Double> = .value(0), ads: AdRevenue? = nil, usage: [StreamUsage] = []
    ) -> ProductSnapshot {
        ProductSnapshot(
            app: AppSummary(id: AppID(rawValue: "6400000001"), name: "Kiln", tint: .lime, listings: [], isPinned: true),
            funnel: [FunnelStep(title: "Downloads", value: downloads, ofPrevious: nil)],
            health: ReleaseHealth(current: nil, previous: nil, rows: []), traffic: [], countries: [],
            reviewsWaiting: 0, provenance: [:], usageStreams: usage, ads: ads
        )
    }

    @Test func funnelAccessibilityLabel() {
        let step = FunnelStep(title: "Downloads", value: .value(12480), ofPrevious: 0.31)
        #expect(ProductModel.funnelLabel(step, isFirst: false) == "Downloads: 12,480, 31% of previous")
        let first = FunnelStep(title: "Product page views", value: .value(118_000), ofPrevious: nil)
        #expect(ProductModel.funnelLabel(first, isFirst: true) == "Product page views: 118,000")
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
        let search = TrafficRow(id: "s", source: "App Store search", downloads: 2131, netRevenue: .value(usd(1056)),
                                share: 0.2)
        #expect(ProductModel.trafficSentence(search) == "2,131 downloads, net revenue $1,056, 20% of downloads")
        let unconnected = TrafficRow(id: "b", source: "App Store browse", downloads: 10,
                                     netRevenue: .notConnected(.revenueCat), share: 0.5)
        #expect(ProductModel
            .trafficSentence(unconnected) == "10 downloads, net revenue not connected, 50% of downloads")
        let absent = TrafficRow(id: "n", source: "Search", downloads: 10,
                                netRevenue: .notAvailable(from: .appStoreConnect), share: 0.5)
        #expect(ProductModel.trafficSentence(absent)
            == "10 downloads, net revenue not available from App Store Connect, 50% of downloads")
        // Shown as "5.0%", so not amber; "4.9%" is.
        #expect(ProductModel.toPaidText(0.0496) == "5.0%")
        #expect(ProductModel.isLowPaid(0.0496) == false)
        #expect(ProductModel.isLowPaid(0.0494) == true)
        #expect(ProductModel.shareText(0.284) == "28%")
        #expect(ProductModel.wholeNumber(12480) == "12,480")
    }
}
