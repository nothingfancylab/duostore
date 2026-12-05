import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Sources: every account the numbers come from, grouped, with when each last synced and which
/// apps use it. Nothing connected shows `EmptySources`.
struct SourcesScreen: View {
    let scenarios: ScenarioController
    @State private var sources: SourcesModel
    @State private var rowWidth: CGFloat = 0

    init(model: AppModel, scenarios: ScenarioController) {
        self.scenarios = scenarios
        _sources = State(initialValue: SourcesModel(app: model))
    }

    private var app: AppModel {
        sources.app
    }

    /// A row lays its five parts out in one line from this inner width; below it, on two lines.
    private static let wideRowWidth: CGFloat = 860

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Theme.Space.section) {
                header
                if sources.hasLoaded {
                    if sources.isEmpty {
                        EmptySources(sources: sources)
                            .accessibilityElement(children: .contain)
                            .accessibilityLabel("No sources connected")
                            .accessibilityIdentifier("sources.empty")
                    } else {
                        content
                    }
                    KeychainNote()
                }
            }
            .padding(Theme.Space.page)
            .frame(maxWidth: 1120, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width - 2 * Theme.Space.page - 2 * Theme.Space.rowHorizontal
            } action: { width in
                rowWidth = width
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollIndicators(.automatic)
        .background(Theme.Color.window)
        .task(id: app.dataRevision) {
            await sources.load()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("screen.sources")
    }

    // MARK: Header

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) {
                headerText
                Spacer(minLength: 8)
                headerButtons
            }
            VStack(alignment: .leading, spacing: 12) {
                headerText
                headerButtons
            }
        }
    }

    private var headerText: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Sources")
                .font(Theme.Font.pageTitle)
                .tracking(-0.24)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if sources.hasLoaded {
                Text(
                    sources.isEmpty
                        ? "Nothing is connected yet. Each source has its own short setup with the steps on the left "
                        + "and the fields on the right."
                        : "Every account the numbers come from. Each row says when it last synced and which apps use it."
                )
                .font(Theme.Font.body)
                .lineSpacing(Theme.Font.bodyLineSpacing)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 560, alignment: .leading)
            }
        }
        .frame(minWidth: 320, alignment: .leading)
    }

    private var headerButtons: some View {
        HStack(spacing: 8) {
            if sources.hasLoaded, sources.isEmpty {
                Button("Explore with sample data") { scenarios.use(.sample) }
                    .buttonStyle(.duostore(.outline, size: .regular))
                    .accessibilityIdentifier("sources.sample")
            }
            Button {
                app.isConnectSheetPresented = true
            } label: {
                HStack(spacing: 8) {
                    Text("+ Connect platform")
                    Text("⌘N")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .opacity(0.7)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.duostore(.primary, size: .regular))
            .accessibilityLabel("Connect platform")
            .accessibilityIdentifier("sources.connect")
        }
        .fixedSize()
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        StatusKey()
        if let error = app.lastRefreshError {
            InlineProblem(message: error, identifier: "sources.refreshError")
        }
        if let error = sources.disconnectError {
            InlineProblem(message: error, identifier: "sources.disconnectError")
        }
        switch sources.groups {
        case .loading:
            EmptyView()
        case let .failed(message):
            Card(padded: false) {
                CardFailure(message: message, card: "Sources") {
                    Task { await sources.load() }
                }
            }
        case let .loaded(groups):
            ForEach(groups) { group in
                Card(padded: false) {
                    SectionLabel(group.title)
                        .padding(.horizontal, Theme.Space.cardHorizontal)
                        .padding(.top, Theme.Space.cardVertical)
                        .padding(.bottom, 8)
                    ForEach(group.rows) { source in
                        SourceRow(
                            sources: sources,
                            source: source,
                            isWide: rowWidth >= Self.wideRowWidth
                        )
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(group.title)
            }
        }
    }
}

/// The legend for the row marks: shape and colour, each with its word.
private struct StatusKey: View {
    private static let entries: [(StatusLevel, String)] = [
        (.ok, SyncState.synced.label),
        (.warning, SyncState.cached.label),
        (.problem, SyncState.needsAction.label),
        (.inactive, SyncState.notConnected.label)
    ]

    var body: some View {
        HStack(spacing: 16) {
            ForEach(Self.entries, id: \.1) { level, text in
                HStack(spacing: 6) {
                    StatusDot(level: level, label: text)
                        .accessibilityHidden(true)
                    Text(text)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(Theme.Font.sub)
        .foregroundStyle(Theme.Color.textMuted)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Status key")
    }
}

/// "Keys and sign-ins stay in this Mac's Keychain. They are not sent to any server."
struct KeychainNote: View {
    var body: some View {
        Text("Keys and sign-ins stay in this Mac's Keychain. They are not sent to any server.")
            .font(Theme.Font.sub)
            .foregroundStyle(Theme.Color.textMuted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("sources.keychainNote")
    }
}
