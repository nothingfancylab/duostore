import DuostoreCore
import Foundation

/// The data sets the app can run on without any store account.
public enum DemoScenario: String, CaseIterable, Sendable {
    /// No apps, no reviews, nothing connected.
    case empty
    /// Seven apps; RevenueCat values filled, store values waiting; 48% done.
    case firstSync
    /// Seven apps with 90 days of data and 40 reviews.
    case sample
    /// `sample` plus extreme names, texts and figures.
    case stress
}

public enum Demo {
    /// In-memory repositories over generated data. The same `(scenario, now, seed)` always gives equal data.
    /// `clock` is used for times the repositories stamp later (reply dates, refresh); it defaults to `now`.
    public static func repositories(
        _ scenario: DemoScenario,
        now: Date,
        seed: UInt64 = 1,
        clock: (@Sendable () -> Date)? = nil
    ) -> Repositories {
        let world = InMemoryWorld(
            world: DemoWorld.make(scenario, now: now, seed: seed),
            clock: clock ?? { now }
        )
        return Repositories(apps: world, metrics: world, reviews: world, sources: world, mcp: world)
    }
}
