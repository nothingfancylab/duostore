import DuostoreCore

/// Long product tables for the `stress` scenario's first pinned app, so the "Show all" toggles,
/// ROAS above, below and at 1, and region-code country names can be seen. Invented values.
enum DemoProductStress {
    /// The app that gets the long tables (the first pinned app) in `stress` only.
    static let appID = AppID(rawValue: DemoApps.profiles[0].id)

    /// The seven usual countries at three quarters of their share, plus seven given as region codes.
    static let countries: [CountryMix] = baseCountryMix.map { mix in
        CountryMix(mix.name, mix.appStore * 0.75, mix.googlePlay * 0.75, mix.revenue * 0.75)
    } + [
        CountryMix("NO", 0.05, 0.02, 0.07),
        CountryMix("NL", 0.04, 0.03, 0.05),
        CountryMix("SE", 0.04, 0.03, 0.05),
        CountryMix("PL", 0.03, 0.05, 0.02),
        CountryMix("MX", 0.04, 0.06, 0.02),
        CountryMix("KR", 0.03, 0.04, 0.03),
        CountryMix("BA", 0.02, 0.02, 0.01)
    ]

    /// Fourteen sources. Shares add up to 1 per store; rows on both stores count on each.
    /// Paid rows have a known ad spend: ROAS 2 (above 1), 0.5 (below 1), exactly 1, and 1.4.
    static let traffic: [TrafficMix] = [
        TrafficMix(store: .appStore, source: "App Store search", share: 0.4, ads: .appleSearchAds, paid: false),
        TrafficMix(store: .appStore, source: "App Store browse", share: 0.12, ads: .appleSearchAds, paid: false),
        TrafficMix(store: .appStore, source: "Apple Search Ads", share: 0.14, ads: .appleSearchAds, paid: true,
                   roas: 2),
        TrafficMix(store: .appStore, source: "App Store in-app events", share: 0.05, ads: .appleSearchAds,
                   paid: false),
        TrafficMix(store: .appStore, source: "Web referrer", share: 0.04, ads: .firebaseAnalytics, paid: false),
        TrafficMix(store: .googlePlay, source: "Google Play search", share: 0.38, ads: .googleAds, paid: false),
        TrafficMix(store: .googlePlay, source: "Google Play explore", share: 0.14, ads: .googleAds, paid: false),
        TrafficMix(store: .googlePlay, source: "Google Ads", share: 0.12, ads: .googleAds, paid: true, roas: 0.5),
        TrafficMix(store: .googlePlay, source: "Google Play pre-registration", share: 0.06, ads: .googleAds,
                   paid: false),
        TrafficMix(store: .googlePlay, source: "Google Play promotions", share: 0.05, ads: .googleAds, paid: false),
        TrafficMix(store: nil, source: "TikTok", share: 0.1, ads: .firebaseAnalytics, paid: true, roas: 1),
        TrafficMix(store: nil, source: "Instagram", share: 0.06, ads: .firebaseAnalytics, paid: false),
        TrafficMix(store: nil, source: "YouTube creators", share: 0.05, ads: .firebaseAnalytics, paid: true,
                   roas: 1.4),
        TrafficMix(
            store: nil, source: "Newsletter and podcast sponsorship from a long partner list", share: 0.04,
            ads: .firebaseAnalytics, paid: false
        )
    ]
}
