import DuostoreCore
import Foundation
import Observation

/// The MCP screen: server state and address, the tools agents may call, connected clients
/// and recent activity. Without a server repository (`AppModel.isMCPServerAvailable`) it is an interface
/// preview: nothing can be turned on.
@MainActor
@Observable
public final class MCPModel {
    /// How many activity rows show at first, and how many more each "Show more" adds.
    public static let activityPageSize = 20
    public static let failureMessage = "The MCP settings could not be loaded."
    public static let changeFailureMessage = "The change could not be saved. Try again."
    public static let nameMessage = "Enter a name for the client."
    /// Why "Turn on" and "Copy address" are off in the preview.
    public static let serverLaterNote = "The MCP server arrives in a later version."

    public let app: AppModel
    public private(set) var isServerOn = false
    public private(set) var address = ""
    public private(set) var tools: [MCPTool] = []
    public private(set) var clients: [MCPClient] = []
    /// Newest first.
    public private(set) var activity: [MCPActivity] = []
    public private(set) var hasLoaded = false
    /// Set when the last load failed; the previous values stay.
    public private(set) var loadError: String?
    /// Set when the last tool switch could not be saved.
    public private(set) var changeError: String?
    /// Set when the last server on/off change could not be saved.
    public private(set) var serverError: String?
    /// A new token, held only until `dismissNewToken()`. The one place it is kept; never logged or saved.
    public private(set) var newToken: String?
    /// Set when the last token change failed; one plain sentence.
    public private(set) var clientError: String?
    /// Saved settings that could not be used, as one plain sentence.
    public private(set) var notice: String?
    /// Counts failed server changes, so each one can be announced, not only the first.
    public private(set) var serverFailureCount = 0
    /// Counts failed tool switch saves, so each one can be announced.
    public private(set) var changeFailureCount = 0
    /// A tool that writes, waiting for the person to confirm before it goes on.
    /// Set instead of switching it on; cleared by `confirmPendingWriteTool()` or `cancelPendingWriteTool()`.
    public var pendingWriteTool: MCPTool?
    public private(set) var visibleActivityCount = MCPModel.activityPageSize
    /// The app's clock at the last load; times are shown relative to its day.
    public private(set) var now: Date
    /// Bumps when a switch change did not happen (held for confirmation, cancelled, or not saved),
    /// so the view can put the switch back to the model's value.
    public private(set) var switchRevision = 0
    /// True while a server on/off change is being saved; further toggles are ignored.
    public private(set) var isTogglingServer = false
    /// The zone times are shown in.
    public let timeZone: TimeZone

    @ObservationIgnored private var generation = 0
    /// Test seam: runs after a load's calls finish and before it decides whether to apply them.
    @ObservationIgnored var loadWillApply: (@MainActor () async -> Void)?

    /// `timeZone` defaults to the Mac's; the app passes GMT when the clock is frozen.
    public init(app: AppModel, timeZone: TimeZone = .current) {
        self.app = app
        self.timeZone = timeZone
        now = app.query(for: .kpiRevenue).now
        calendar = Self.calendar(timeZone)
        dateStyle = Self.dateStyle(calendar)
        timeStyle = Self.timeStyle(calendar)
    }

    public var serverStateText: String {
        isServerOn ? "MCP server is on" : "MCP server is off"
    }

    /// False in the preview, and while a change is being saved.
    public var canToggleServer: Bool {
        app.isMCPServerAvailable && !isTogglingServer
    }

    /// "Will be reachable from this Mac only, while the app is open." in the preview.
    public var reachabilityText: String {
        app.isMCPServerAvailable
            ? "Reachable from this Mac only. Runs while the app is open."
            : "Will be reachable from this Mac only, while the app is open."
    }

    /// The newest activity, `visibleActivityCount` at most.
    public var visibleActivity: [MCPActivity] {
        Array(activity.prefix(visibleActivityCount))
    }

    public var hasMoreActivity: Bool {
        activity.count > visibleActivityCount
    }

    /// How many rows the next "Show more" adds.
    public var nextActivityPage: Int {
        min(Self.activityPageSize, max(activity.count - visibleActivityCount, 0))
    }

    public func showMoreActivity() {
        visibleActivityCount += Self.activityPageSize
    }

    // MARK: Loading

    /// A newer load, or a change made while it ran, supersedes this one; a cancelled load leaves
    /// the previous state. A pending confirmation survives a reload.
    public func load() async {
        generation += 1
        let mine = generation
        let repo = app.repositories.mcp
        let loadNow = app.query(for: .kpiRevenue).now
        let result: Result<Snapshot, Error>
        do {
            async let isOn = repo.isServerOn()
            async let address = repo.address()
            async let tools = repo.tools()
            async let clients = repo.clients()
            async let activity = repo.activity()
            async let notice = repo.notice()
            result = try await .success(Snapshot(
                isServerOn: isOn, address: address, tools: tools, clients: clients, activity: activity,
                notice: notice
            ))
        } catch {
            result = .failure(error)
        }

        await loadWillApply?()
        guard !Task.isCancelled, mine == generation else { return }
        switch result {
        case let .success(snapshot):
            isServerOn = app.isMCPServerAvailable && snapshot.isServerOn
            address = snapshot.address
            tools = snapshot.tools
            clients = snapshot.clients
            activity = snapshot.activity.sorted { ($0.date, $1.id) > ($1.date, $0.id) }
            notice = snapshot.notice
            loadError = nil
            now = loadNow
            hasLoaded = true
        case .failure:
            loadError = Self.failureMessage
        }
    }

    // MARK: Changes

    /// Turns the server on or off, then reloads the app so the sidebar's indicator follows.
    /// A toggle while another is being saved is ignored, and so is every toggle in the preview.
    public func toggleServer() async {
        guard app.isMCPServerAvailable, !isTogglingServer else { return }
        isTogglingServer = true
        defer { isTogglingServer = false }
        let target = !isServerOn
        generation += 1
        do {
            try await app.repositories.mcp.setServerOn(target)
            serverError = nil
            // State and address come from one load, so "on" never shows with the old address.
            await load()
        } catch {
            if !(error is CancellationError) {
                serverError = (error as? MCPError) == .noFreePort ? MCPError.noFreePortMessage : Self
                    .changeFailureMessage
                serverFailureCount += 1
            }
            // A failed save of "off" still stops the server, and a failed "on" may leave it off: show the truth.
            await load()
            return
        }
        await app.reload()
    }

    /// Switches a tool. Switching on a tool that writes only asks: it sets `pendingWriteTool`.
    public func setTool(_ name: String, on isOn: Bool) async {
        guard let tool = tools.first(where: { $0.name == name }), tool.isOn != isOn else { return }
        if isOn, tool.writes {
            pendingWriteTool = tool
            // The switch stays off until confirmed.
            switchRevision += 1
            return
        }
        await save(name, on: isOn)
    }

    /// Switches the pending writing tool on and clears it.
    public func confirmPendingWriteTool() async {
        guard let tool = pendingWriteTool else { return }
        pendingWriteTool = nil
        await save(tool.name, on: true)
    }

    /// Leaves the pending writing tool off and clears it.
    public func cancelPendingWriteTool() {
        pendingWriteTool = nil
        switchRevision += 1
    }

    private func save(_ name: String, on isOn: Bool) async {
        // A load that started before this change must not put the old value back.
        generation += 1
        do {
            try await app.repositories.mcp.setTool(name, on: isOn)
        } catch {
            if !(error is CancellationError) {
                changeError = Self.changeFailureMessage
                changeFailureCount += 1
            }
            switchRevision += 1
            return
        }
        changeError = nil
        if let index = tools.firstIndex(where: { $0.name == name }) {
            tools[index].isOn = isOn
        }
    }

    // MARK: Clients

    /// Registers a client and holds its token in `newToken` until `dismissNewToken()`.
    public func createClient(named name: String) async {
        generation += 1
        do {
            newToken = try await app.repositories.mcp.createClient(named: name)
            clientError = nil
        } catch MCPError.invalidName {
            clientError = Self.nameMessage
            return
        } catch {
            if !(error is CancellationError) {
                clientError = Self.changeFailureMessage
            }
            return
        }
        await load()
    }

    /// Forgets the token, and any sentence about the last token change.
    public func dismissNewToken() {
        newToken = nil
        clientError = nil
    }

    /// Removes the client. When saving fails the client is still revoked here and a sentence says so.
    public func revoke(_ client: MCPClient) async {
        generation += 1
        do {
            try await app.repositories.mcp.revokeClient(client.id)
            clientError = nil
        } catch {
            if !(error is CancellationError) {
                clientError = Self.changeFailureMessage
            }
        }
        await load()
    }

    public enum SetupClient: Sendable, CaseIterable {
        case claudeCode
        case cursor

        public var title: String {
            self == .claudeCode ? "Claude Code" : "Cursor"
        }
    }

    /// The text that connects `client` to this server. It holds the address and the placeholder
    /// `<token>`, never a token: the sheet puts the real one in when it copies.
    public func setupLine(for client: SetupClient) -> String {
        switch client {
        case .claudeCode:
            "claude mcp add --transport http duostore \(address) --header \"Authorization: Bearer <token>\""
        case .cursor:
            "{\"mcpServers\": {\"duostore\": {\"url\": \"\(address)\", "
                + "\"headers\": {\"Authorization\": \"Bearer <token>\"}}}}"
        }
    }

    /// The command that adds this server to Claude Code by its address alone: the client then signs in
    /// by itself, after the person allows it in the app.
    public var addByAddressLine: String {
        "claude mcp add --transport http duostore \(address)"
    }

    // MARK: Text

    /// "08:12" for a time on the same day as `now`, otherwise "Nov 26".
    public func activityTime(_ date: Date) -> String {
        isSameDay(date, now) ? date.formatted(timeStyle) : date.formatted(dateStyle)
    }

    /// "Last used today, 08:12", "Last used Nov 26" or "Not used yet".
    public func lastUsedText(_ date: Date?) -> String {
        guard let date else { return "Not used yet" }
        if isSameDay(date, now) {
            return "Last used today, \(date.formatted(timeStyle))"
        }
        return "Last used \(date.formatted(dateStyle))"
    }

    // MARK: Helpers

    private struct Snapshot: Sendable {
        let isServerOn: Bool
        let address: String
        let tools: [MCPTool]
        let clients: [MCPClient]
        let activity: [MCPActivity]
        let notice: String?
    }

    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let dateStyle: Date.FormatStyle
    @ObservationIgnored private let timeStyle: Date.VerbatimFormatStyle

    /// Times use the fixed locale and the Gregorian calendar in `timeZone`.
    private static func calendar(_ zone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    /// "Nov 26".
    private static func dateStyle(_ calendar: Calendar) -> Date.FormatStyle {
        var style = Date.FormatStyle(date: .omitted, time: .omitted).month(.abbreviated).day()
        style.locale = Locale(identifier: "en_US")
        style.calendar = calendar
        style.timeZone = calendar.timeZone
        return style
    }

    /// 24-hour "08:12".
    private static func timeStyle(_ calendar: Calendar) -> Date.VerbatimFormatStyle {
        Date.VerbatimFormatStyle(
            format: "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            locale: Locale(identifier: "en_US"),
            timeZone: calendar.timeZone,
            calendar: calendar
        )
    }

    private func isSameDay(_ lhs: Date, _ rhs: Date) -> Bool {
        calendar.isDate(lhs, inSameDayAs: rhs)
    }
}
