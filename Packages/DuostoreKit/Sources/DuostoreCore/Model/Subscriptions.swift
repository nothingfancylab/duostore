import Foundation

/// One figure of a subscription source's overview, such as active subscriptions or MRR.
public struct SubscriptionFigure: Equatable, Sendable {
    /// The source's own id of the figure, such as "active_subscriptions" or "mrr".
    public let id: String
    public let title: String
    /// A count, or an amount in `currency`; not available when the source did not send the figure, waiting
    /// while an amount cannot be converted yet.
    public let value: Availability<Double>
    /// The code an amount is in; nil for a count.
    public let currency: String?
    /// The days the figure covers, counted back from its update time: 0 for a value at that moment.
    public let periodDays: Int

    public init(id: String, title: String, value: Availability<Double>, currency: String?, periodDays: Int) {
        self.id = id
        self.title = title
        self.value = value
        self.currency = currency
        self.periodDays = periodDays
    }
}

/// What a subscription source (RevenueCat) gave at its last sync, for the whole project it reads.
public struct SubscriptionOverview: Equatable, Sendable {
    public let source: SourceKind
    /// The project's name, or its id when the name was not read.
    public let project: String
    /// When the source last computed the figures; nil when it did not say.
    public let updatedAt: Date?
    public let figures: [SubscriptionFigure]

    public init(source: SourceKind, project: String, updatedAt: Date?, figures: [SubscriptionFigure]) {
        self.source = source
        self.project = project
        self.updatedAt = updatedAt
        self.figures = figures
    }
}
