/// Every card that can carry its own store-filter override.
public enum CardID: String, CaseIterable, Hashable, Sendable {
    case kpiRevenue
    case kpiSubscribers
    case kpiDownloads
    case kpiRating
    case attention
    case pulse
    case waitingReviews
    case funnel
    case health
    case traffic
    case countries
    case productReviews
}
