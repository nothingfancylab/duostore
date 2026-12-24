import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Product detail for one app: header, funnel, release health and ad revenue, traffic, countries and reviews.
/// `RouteHost` gives it `.id(appID)`, so another app gets a new screen and model, never the
/// previous app's numbers.
struct ProductScreen: View {
    @State private var product: ProductModel

    init(model: AppModel, id: AppID) {
        _product = State(initialValue: ProductModel(app: model, id: id))
    }

    var body: some View {
        Group {
            if product.isUnavailable {
                unavailable
            } else {
                content
            }
        }
        .background(Theme.Color.window)
        .task(id: product.loadKey) {
            await product.load()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.product")
    }

    private var trafficGoesUnderFunnel: Bool {
        guard case let .loaded(snapshot) = product.snapshot else { return false }
        return ProductModel.trafficGoesUnderFunnel(snapshot)
    }

    private var content: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                ProductHeader(product: product)
                FlexRow(minimumWidths: [560, 360], weights: [3, 2]) {
                    VStack(alignment: .leading, spacing: Theme.Space.section) {
                        FunnelCard(product: product)
                        if trafficGoesUnderFunnel {
                            TrafficTable(product: product)
                        }
                    }
                    VStack(alignment: .leading, spacing: Theme.Space.section) {
                        ReleaseHealthCard(product: product)
                        AdsCard(product: product)
                        UsageCard(product: product)
                    }
                }
                if !trafficGoesUnderFunnel {
                    TrafficTable(product: product)
                }
                // As in the mock-up: side by side (flex 2 : 3) when wide, stacked when narrow.
                FlexRow(minimumWidths: [480, 560], weights: [2, 3]) {
                    CountriesTable(product: product)
                    ProductReviewsCard(product: product)
                }
            }
            .padding(Theme.Space.page)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
    }

    private var unavailable: some View {
        VStack(spacing: 16) {
            Text(ProductModel.unavailableMessage)
                .font(Theme.Font.cardTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Button("Back to Overview") {
                product.app.route = .overview
            }
            .buttonStyle(.duostore(.secondary, size: .regular))
            .accessibilityIdentifier("product.backToOverview")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("App not available")
        .accessibilityIdentifier("product.unavailable")
    }
}
