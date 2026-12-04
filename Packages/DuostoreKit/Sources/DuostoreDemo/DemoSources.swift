import DuostoreCore
import Foundation

enum DemoSources {
    static let address = "http://127.0.0.1:8765/mcp"

    /// The design's tools, in order. Read-only tools start on; the one that writes starts off.
    static let tools: [MCPTool] = [
        MCPTool(name: "list_apps", summary: "Every app, its stores and its current version status.",
                writes: false, isOn: true),
        MCPTool(name: "get_overview",
                summary: "Net revenue, subscribers, downloads and rating for all apps or one store.",
                writes: false, isOn: true),
        MCPTool(name: "get_app_metrics", summary: "Funnel, traffic, countries and release health for one app.",
                writes: false, isOn: true),
        MCPTool(name: "list_reviews",
                summary: "Reviews from both stores, filtered by app, store, stars or reply state.",
                writes: false, isOn: true),
        MCPTool(name: "list_saved_replies", summary: "The saved replies you wrote in this app.",
                writes: false, isOn: true),
        MCPTool(name: "reply_to_review", summary: "Sends a reply to one review on the App Store or Google Play.",
                writes: true, isOn: false)
    ]

    static let savedReplies: [SavedReply] = [
        SavedReply(id: "thanks", title: "Thank you",
                   text: "Thank you for your review. We are glad the app helps you."),
        SavedReply(id: "fix-coming", title: "Fix on the way",
                   text: "Thank you for your review. We are looking into this and will fix it in the next update."),
        SavedReply(id: "more-details", title: "Ask for details",
                   text: "Sorry about the trouble. Could you write to us from the app's help page so we can look closer?")
    ]

    /// Four sources at 60%, 35%, 100% and 0%: a mean of 48.75, shown as 48.
    static let firstSyncProgress: FirstSyncProgress = {
        let rows = [
            FirstSyncRow(source: .appStoreConnect, fraction: 0.6, note: "Reviews and sales · 60%"),
            FirstSyncRow(source: .googlePlay, fraction: 0.35, note: "Reviews and vitals · 35%"),
            FirstSyncRow(source: .revenueCat, fraction: 1, note: "Done"),
            FirstSyncRow(source: .firebaseAnalytics, fraction: 0, note: "Queued")
        ]
        let hundredths = rows.map { Int(($0.fraction * 100).rounded()) }.reduce(0, +)
        return FirstSyncProgress(percent: hundredths / rows.count, rows: rows)
    }()

    static func clients(_ scenario: DemoScenario, now: Date) -> [MCPClient] {
        let base = [
            MCPClient(id: "desktop-agent", name: "Desktop agent", lastUsed: now.addingTimeInterval(-2 * 3600)),
            MCPClient(id: "terminal-agent", name: "Terminal agent", lastUsed: now.addingTimeInterval(-5 * 86400))
        ]
        guard scenario == .stress else { return base }
        let extras = (1 ... 10).map { index in
            MCPClient(id: "stress-agent-\(index)", name: "Editor agent \(index)",
                      lastUsed: index.isMultiple(of: 3) ? nil : now.addingTimeInterval(-Double(index) * 86400))
        }
        let long = MCPClient(
            id: "stress-agent-long",
            name: "Shared build machine agent for the nightly release pipeline of every app in this workspace",
            lastUsed: now.addingTimeInterval(-30 * 60)
        )
        return base + [long] + extras
    }

    static func activity(_ scenario: DemoScenario, now: Date) -> [MCPActivity] {
        let base = [
            MCPActivity(id: "activity-1", date: now.addingTimeInterval(-2 * 3600), tool: "list_reviews",
                        summary: "Needs reply, all apps · 12 results", wrote: false, client: "Desktop agent"),
            MCPActivity(id: "activity-2", date: now.addingTimeInterval(-2 * 3600 - 180), tool: "get_overview",
                        summary: "Last 7 days, all platforms", wrote: false, client: "Desktop agent"),
            MCPActivity(id: "activity-3", date: now.addingTimeInterval(-5 * 86400), tool: "get_app_metrics",
                        summary: "Kiln Timer · countries", wrote: false, client: "Terminal agent")
        ]
        guard scenario == .stress else { return base }
        let tools = ["list_apps", "get_overview", "list_reviews", "reply_to_review", "get_app_metrics"]
        let extras = (1 ... 42).map { index in
            let tool = tools[index % tools.count]
            return MCPActivity(
                id: "stress-activity-\(index)",
                date: now.addingTimeInterval(-Double(index) * 2700),
                tool: tool,
                summary: tool == "reply_to_review" ? "Mapwren · Google Play · reply sent" : "Call \(index) · all apps",
                wrote: tool == "reply_to_review",
                client: "Editor agent \(index % 10 + 1)"
            )
        }
        return base + extras
    }

    static func sources(_ scenario: DemoScenario, now: Date, apps: [AppSummary]) -> [SourceStatus] {
        let onAppStore = apps.filter { $0.listings.contains { $0.store == .appStore } }.map(\.id)
        let onPlay = apps.filter { $0.listings.contains { $0.store == .googlePlay } }.map(\.id)
        let all = apps.map(\.id)
        let adFunded = [AppID(rawValue: "kiln-timer"), AppID(rawValue: "mapwren")]
        let ago: (Double) -> Date = { now.addingTimeInterval(-$0 * 60) }
        return SourceKind.allCases.map { kind in
            switch scenario {
            case .empty:
                notConnected(kind)
            case .firstSync:
                firstSyncSource(kind, now: now, onAppStore: onAppStore, onPlay: onPlay, all: all)
            case .sample, .stress:
                switch kind {
                case .appStoreConnect:
                    synced(kind, account: "Team key · DEMOKEY01", at: ago(2), apps: onAppStore)
                case .googlePlay:
                    synced(kind, account: "Service account", at: ago(5), apps: onPlay)
                case .revenueCat:
                    synced(kind, account: "Read-only key", at: ago(9), apps: all)
                case .adMob:
                    SourceStatus(kind: kind, state: .cached, account: "Demo account", lastSync: ago(60),
                                 detail: "Today’s AdMob numbers are still being filled in.", apps: adFunded)
                case .firebaseAnalytics:
                    synced(kind, account: scenario == .stress
                        ? "Service account · analytics-reader-for-every-demo-app-in-this-workspace · Viewer"
                        : "Service account · Viewer", at: ago(14), apps: all)
                case .appleSearchAds, .googleAds, .crashlytics:
                    notConnected(kind)
                }
            }
        }
    }

    private static func firstSyncSource(
        _ kind: SourceKind, now: Date, onAppStore: [AppID], onPlay: [AppID], all: [AppID]
    ) -> SourceStatus {
        switch kind {
        case .appStoreConnect:
            syncing(kind, account: "Team key · DEMOKEY01", percent: 60, apps: onAppStore)
        case .googlePlay:
            syncing(kind, account: "Service account", percent: 35, apps: onPlay)
        case .revenueCat:
            synced(kind, account: "Read-only key", at: now.addingTimeInterval(-60), apps: all)
        case .firebaseAnalytics:
            syncing(kind, account: "Service account · Viewer", percent: 0, apps: all)
        default:
            notConnected(kind)
        }
    }

    private static func synced(_ kind: SourceKind, account: String, at date: Date, apps: [AppID]) -> SourceStatus {
        SourceStatus(kind: kind, state: .synced, account: account, lastSync: date,
                     detail: "Last pull finished without errors.", apps: apps)
    }

    private static func syncing(_ kind: SourceKind, account: String, percent: Int, apps: [AppID]) -> SourceStatus {
        let detail = percent == 0 ? "First sync queued." : "First sync in progress · \(percent)%"
        return SourceStatus(kind: kind, state: .synced, account: account, lastSync: nil, detail: detail, apps: apps)
    }

    private static func notConnected(_ kind: SourceKind) -> SourceStatus {
        let detail = switch kind {
        case .appleSearchAds: "Ad spend for App Store campaigns is missing, so profit is incomplete."
        case .googleAds: "Ad spend for Google Play campaigns is missing, so profit is incomplete."
        case .crashlytics: "Crash-free users and crash reports are missing."
        default: "Not connected."
        }
        return SourceStatus(kind: kind, state: .notConnected, account: nil, lastSync: nil, detail: detail, apps: [])
    }
}
