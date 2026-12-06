import DuostoreCore
import Foundation
import Observation

/// One card on the Sources screen: a group title and its sources, in `SourceKind` order.
public struct SourceGroupSection: Identifiable, Equatable, Sendable {
    public let title: String
    public let rows: [SourceStatus]

    public var id: String {
        title
    }

    public init(title: String, rows: [SourceStatus]) {
        self.title = title
        self.rows = rows
    }
}

/// What a source row's button does.
public enum SourceAction: String, CaseIterable, Hashable, Sendable {
    /// Opens the connect sheet.
    case connect
    /// Opens the connect sheet to repair the source.
    case fix
    /// Refreshes every source.
    case retry

    public var title: String {
        switch self {
        case .connect: "Connect"
        case .fix: "Fix"
        case .retry: "Retry"
        }
    }
}

/// A source row's app chips: the first few names, then a "+N more" chip.
public struct AppChipList: Equatable, Sendable {
    public let shown: [String]
    /// The names after the shown ones, for the "+N more" chip's accessibility label.
    public let hidden: [String]
    /// Every name, for the tooltip.
    public let allNames: String

    public init(shown: [String], hidden: [String], allNames: String) {
        self.shown = shown
        self.hidden = hidden
        self.allNames = allNames
    }

    public var hiddenCount: Int {
        hidden.count
    }

    /// "+26 more", or nil when every name is shown.
    public var moreTitle: String? {
        hiddenCount > 0 ? "+\(hiddenCount) more" : nil
    }
}

/// The Sources screen: every account the numbers come from, grouped as "Stores",
/// "Revenue and ads" and "Analytics and crashes".
@MainActor
@Observable
public final class SourcesModel {
    /// Shown in place of the groups when the sources could not be read.
    public static let failureMessage = "The sources could not be loaded."

    public let app: AppModel
    public private(set) var groups: Loadable<[SourceGroupSection]> = .loading
    /// False until the first load has applied; the screen shows neither state before that.
    public private(set) var hasLoaded = false
    /// The failure from the last `disconnect(_:)`, or nil.
    public private(set) var disconnectError: String?
    /// The app's clock when the shown sources were loaded; ages are measured from it.
    public private(set) var now: Date

    @ObservationIgnored private var generation = 0
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    public init(app: AppModel) {
        self.app = app
        now = app.query(for: .kpiRevenue).now
    }

    /// True once loaded when no source is connected.
    public var isEmpty: Bool {
        guard case let .loaded(groups) = groups else { return false }
        return groups.allSatisfy { group in group.rows.allSatisfy { $0.state == .notConnected } }
    }

    /// The first-release sources, for the empty state's "Not connected" list.
    public var firstReleaseKinds: [SourceKind] {
        SourceKind.allCases.filter(\.isInFirstRelease)
    }

    /// The sources outside the first release, for the empty state's note.
    public var laterKinds: [SourceKind] {
        SourceKind.allCases.filter { !$0.isInFirstRelease }
    }

    /// A newer load supersedes this one; a cancelled load leaves the previous state.
    public func load() async {
        generation += 1
        let mine = generation
        let repos = app.repositories
        let loadNow = app.query(for: .kpiRevenue).now
        let result: Result<[SourceStatus], Error>
        do {
            result = try await .success(repos.sources.sources())
        } catch {
            result = .failure(error)
        }

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        switch result {
        case let .success(sources):
            groups = .loaded(Self.sections(sources))
        case .failure:
            groups = .failed(Self.failureMessage)
        }
        now = loadNow
        hasLoaded = true
    }

    /// Refreshes every source through the app (the sync button's action), which reloads this screen.
    /// A failure is left in `app.lastRefreshError`.
    public func retry() async {
        await app.refresh()
    }

    /// Opens the connect sheet, on the source's own form when it has one.
    public func openConnect(_ kind: SourceKind) {
        app.connectSheetSource = app.connections?.descriptor(for: kind) == nil ? nil : kind
        app.connectSheetEdits = false
        app.isConnectSheetPresented = true
    }

    /// True for a connected source while the person's own data shows.
    public func canDisconnect(_ source: SourceStatus) -> Bool {
        app.connections != nil && app.isShowingOwnData && source.state != .notConnected
    }

    /// True for a connected source with an account (its key could be read) and a field that can change.
    public func canEdit(_ source: SourceStatus) -> Bool {
        canDisconnect(source) && source.account != nil
            && app.connections?.descriptor(for: source.kind)?.canEdit == true
    }

    /// Opens the source's edit form ("Edit…").
    public func openEdit(_ kind: SourceKind) {
        app.openConnectionEdit(kind)
    }

    /// Removes the source's key and data, then reloads. A failure is left in `disconnectError`.
    public func disconnect(_ kind: SourceKind) async {
        guard let connections = app.connections else { return }
        do {
            try await connections.disconnect(kind)
            disconnectError = nil
        } catch let failure as SourceFailure {
            disconnectError = failure.message
        } catch {
            disconnectError = Self.disconnectFailure
        }
        await app.reload()
    }

    public static let disconnectFailure = "The source could not be disconnected. Try again."

    // MARK: Row text

    /// Chips shown before "+N more".
    public static let chipLimit = 4

    /// The row's button, or nil when it needs none (synced, or outside the first release).
    public func action(_ source: SourceStatus) -> SourceAction? {
        guard isAvailable(source.kind) else { return nil }
        switch source.state {
        case .notConnected: return .connect
        case .needsAction: return .fix
        case .cached: return .retry
        case .synced: return nil
        }
    }

    /// The row's button title: "Connect", "Fix", "Retry", or nil when it needs none.
    public func rowAction(_ source: SourceStatus) -> String? {
        action(source)?.title
    }

    /// At most `chipLimit` names, then how many more.
    public static func chips(_ names: [String]) -> AppChipList {
        AppChipList(
            shown: Array(names.prefix(chipLimit)),
            hidden: Array(names.dropFirst(chipLimit)),
            allNames: names.joined(separator: ", ")
        )
    }

    /// The chips for the apps that use `source`.
    public func chips(for source: SourceStatus) -> AppChipList {
        Self.chips(appNames(source))
    }

    /// False for the sources that are not in the first release, and, with the person's own data, for one this
    /// version has no connect form for.
    public func isAvailable(_ kind: SourceKind) -> Bool {
        guard kind.isInFirstRelease else { return false }
        guard app.isShowingOwnData, let connections = app.connections else { return true }
        return connections.descriptor(for: kind) != nil
    }

    /// The empty screen's line for a source: what connecting finds, or why it cannot be connected here.
    public func setupText(_ kind: SourceKind) -> String {
        isAvailable(kind) ? Self.setupSummary(kind) : kind.unavailableReason ?? Self.setupSummary(kind)
    }

    /// The line under a row's name: what the source gives, or why it cannot be connected in this version.
    public func summary(_ source: SourceStatus) -> String {
        if !isAvailable(source.kind), source.state == .notConnected, let reason = source.kind.unavailableReason {
            return reason
        }
        return Self.whatItGives(source.kind)
    }

    /// "Synced 2 min ago", "Cached · 1 h old", "Needs action", "Not connected", "Not in this version yet".
    public func syncText(_ source: SourceStatus) -> String {
        guard isAvailable(source.kind) || source.state != .notConnected else { return "Not in this version yet" }
        switch source.state {
        case .synced:
            guard let lastSync = source.lastSync else { return source.detail ?? SyncState.synced.label }
            return "Synced \(Format.age(of: lastSync, now: now))"
        case .cached:
            guard let lastSync = source.lastSync else { return "Cached" }
            return "Cached · \(Self.old(Format.age(of: lastSync, now: now)))"
        case .needsAction, .notConnected:
            return source.state.label
        }
    }

    /// The mark shown next to the sync text.
    public func statusLevel(_ source: SourceStatus) -> StatusLevel {
        switch source.state {
        case .synced: .ok
        case .cached: .warning
        case .needsAction: .problem
        case .notConnected: .inactive
        }
    }

    /// The analytics state the row explains under it, with "Turn On Analytics Reports…" when it applies; nil
    /// when the source has no analytics or its data is in hand.
    public func analyticsNotice(_ source: SourceStatus) -> AnalyticsState? {
        guard let state = source.analytics, source.state != .notConnected else { return nil }
        if case .loaded = state {
            return nil
        }
        return state
    }

    /// The names of the apps that use this source, in its order; unknown ids are skipped.
    public func appNames(_ source: SourceStatus) -> [String] {
        guard case let .loaded(apps) = app.apps else { return [] }
        let names = Dictionary(apps.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        return source.apps.compactMap { names[$0] }
    }

    /// What a source brings, on its Sources row.
    public static func whatItGives(_ kind: SourceKind) -> String {
        switch kind {
        case .appStoreConnect: "Reviews and replies, sales, version status"
        case .googlePlay: "Reviews and replies"
        case .revenueCat: "Subscriptions, trials, MRR"
        case .adMob: "Estimated ad earnings and impressions"
        case .appleSearchAds: "Ad spend and installs"
        case .googleAds: "Ad spend and conversions"
        case .firebaseAnalytics: "Active users, new users, sessions, version adoption"
        case .crashlytics: kind.unavailableReason ?? ""
        }
    }

    /// What connecting a source finds, on the empty Sources screen.
    public static func setupSummary(_ kind: SourceKind) -> String {
        switch kind {
        case .appStoreConnect: "Finds your iOS and Mac apps. Reviews, sales, version status."
        case .googlePlay: "Reviews of the Android apps you name, and replies to them."
        case .revenueCat: "Subscribers, trials, subscription revenue."
        case .adMob: "Estimated ad earnings and impressions per app."
        case .firebaseAnalytics: "Active users and sessions per app stream, and version adoption."
        case .crashlytics: whatItGives(kind)
        case .appleSearchAds, .googleAds: whatItGives(kind) + "."
        }
    }

    // MARK: Helpers

    private static func sections(_ sources: [SourceStatus]) -> [SourceGroupSection] {
        SourceGroup.allCases.compactMap { group in
            let rows = sources.filter { $0.kind.group == group }
            return rows.isEmpty ? nil : SourceGroupSection(title: group.title, rows: rows)
        }
    }

    /// "1 h ago" becomes "1 h old"; "just now" stays.
    private static func old(_ age: String) -> String {
        age.hasSuffix(" ago") ? String(age.dropLast(4)) + " old" : age
    }
}
