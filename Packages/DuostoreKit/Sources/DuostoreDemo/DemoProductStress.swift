import DuostoreCore

/// Long product tables for the `stress` scenario's first pinned app, so the "Show all" toggles,
/// many traffic sources and region-code country names can be seen. Invented values.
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
    static let traffic: [TrafficMix] = [
        TrafficMix(store: .appStore, source: "App Store search", share: 0.4),
        TrafficMix(store: .appStore, source: "App Store browse", share: 0.12),
        TrafficMix(store: .appStore, source: "App Store product page link", share: 0.14),
        TrafficMix(store: .appStore, source: "App Store in-app events", share: 0.05),
        TrafficMix(store: .appStore, source: "Web referrer", share: 0.04),
        TrafficMix(store: .googlePlay, source: "Google Play search", share: 0.38),
        TrafficMix(store: .googlePlay, source: "Google Play explore", share: 0.14),
        TrafficMix(store: .googlePlay, source: "Google Play web store", share: 0.12),
        TrafficMix(store: .googlePlay, source: "Google Play pre-registration", share: 0.06),
        TrafficMix(store: .googlePlay, source: "Google Play promotions", share: 0.05),
        TrafficMix(store: nil, source: "Shared links", share: 0.1),
        TrafficMix(store: nil, source: "Instagram", share: 0.06),
        TrafficMix(store: nil, source: "YouTube creators", share: 0.05),
        TrafficMix(store: nil, source: "Newsletter and podcast sponsorship from a long partner list", share: 0.04)
    ]
}
