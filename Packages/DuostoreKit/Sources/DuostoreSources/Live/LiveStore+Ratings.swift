import DuostoreCore
import Foundation

/// The average App Store rating from Apple's public lookup: per app over the storefronts asked, and on
/// the overview over the apps shown, both weighted by rating count. There is no history, so no change
/// and no trend.
extension LiveStore {
    static let waitingForRatings = "Waiting for ratings"
    static let noRatings = "No ratings yet"
    static let ratingsSource = "App Store public lookup"
    /// Apple's public lookup is not a connected source.
    static let ratingCoverage = Coverage(stores: [.appStore], sources: [])

    /// The Average rating tile; nil when the App Store is not in the filter or has not synced.
    func ratingKPI(_ query: MetricQuery, apps: [AppSummary]) -> KPI? {
        guard appStoreSales(query.store) != nil else { return nil }
        let title = "Average rating"
        guard let ratings else {
            return KPI(title: title, value: .waiting(Self.waitingForRatings), delta: nil,
                       sub: Self.waitingForRatings, spark: [], provenance: Self.ratingProvenance(nil))
        }
        let rated = apps.compactMap { ratings.apps[$0.id] }
        guard let mean = Self.weightedMean(rated) else {
            // Nothing is counted, so the tile covers nothing.
            return KPI(title: title, value: .value("—"), delta: nil, sub: Self.noRatings, spark: [],
                       provenance: Self.ratingProvenance(ratings))
        }
        let count = rated.reduce(0) { $0 + $1.count }
        let storefronts = Set(rated.flatMap(\.storefronts)).count
        return KPI(
            title: title,
            value: .value(Format.rating(mean) + " ★"),
            delta: nil,
            sub: "\(Format.count(Double(count))) \(count == 1 ? "rating" : "ratings") in \(storefronts) "
                + (storefronts == 1 ? "storefront" : "storefronts"),
            spark: [],
            provenance: Self.ratingProvenance(ratings),
            covers: Self.ratingCoverage
        )
    }

    /// One app's average rating; nil until ratings are fetched and when the app has none.
    func rating(of app: AppID) -> Double? {
        ratings?.apps[app]?.average
    }

    /// The release-health row of an App Store app. Only the current value: the lookup has no history.
    func ratingHealthRow(_ app: AppID) -> HealthRow {
        let previous = Availability<String>.notAvailable(from: .appStoreConnect)
        guard let ratings else {
            return HealthRow(title: "Average rating", current: .waiting(Self.waitingForRatings), previous: previous)
        }
        let current = ratings.apps[app].map { Format.rating($0.average) } ?? "—"
        return HealthRow(title: "Average rating", current: .value(current), previous: previous)
    }

    /// The health card's provenance for an App Store app.
    func ratingHealthProvenance() -> Provenance {
        let rating = ratings.map {
            "\(Self.ratingsSource), all versions; storefronts \($0.storefronts.joined(separator: ", "))"
        } ?? Self.waitingForRatings
        return Provenance(rows: [
            ProvenanceRow(label: "Versions", text: "App Store Connect version and release status"),
            ProvenanceRow(label: "Rating", text: rating)
        ])
    }

    /// Mean of the apps' averages weighted by their counts; nil when no app has a rating.
    static func weightedMean(_ ratings: [AppRating]) -> Double? {
        let count = ratings.reduce(0) { $0 + $1.count }
        guard count > 0 else { return nil }
        return ratings.reduce(0.0) { $0 + $1.average * Double($1.count) } / Double(count)
    }

    static func ratingProvenance(_ ratings: StoreRatings?) -> Provenance {
        var rows = [ProvenanceRow(label: "Source", text: ratingsSource)]
        if let ratings {
            rows.append(ProvenanceRow(label: "Storefronts", text: ratings.storefronts.joined(separator: ", ")))
        } else {
            rows.append(ProvenanceRow(label: "Storefronts", text: waitingForRatings))
        }
        rows.append(ProvenanceRow(label: "Counts", text: "All versions"))
        return Provenance(rows: rows)
    }
}
