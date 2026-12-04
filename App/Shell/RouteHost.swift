import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Shows the screen for the current route; a screen's root view carries the accessibility identifier `screen.<route>`.
struct RouteHost: View {
    let model: AppModel
    let scenarios: ScenarioController

    var body: some View {
        switch model.route {
        case .overview:
            OverviewScreen(model: model, scenarios: scenarios)
        case .reviews:
            ReviewsScreen(model: model)
        case let .product(id):
            // A new identity per app: switching apps never shows the previous app's model.
            ProductScreen(model: model, id: id)
                .id(id)
        case .sources:
            SourcesScreen(model: model, scenarios: scenarios)
        case .mcp:
            MCPScreen(model: model)
        }
    }
}

extension AppModel {
    /// The name of a loaded app, or nil while loading or when the id is unknown.
    func appName(for id: AppID) -> String? {
        guard case let .loaded(apps) = apps else { return nil }
        return apps.first { $0.id == id }?.name
    }
}
