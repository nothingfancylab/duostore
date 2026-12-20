import DuostoreDemo
import Foundation

/// Launch arguments:
/// - `-scenario <empty|firstSync|sample|stress>` picks the demo data (default `empty`).
/// - `-gallery YES` opens the component gallery (debug builds).
/// - `-frozenNow <ISO 8601>` fixes the clock, for screenshots and UI tests.
/// - `-mcpStateDirectory <path or name>` keeps the MCP server's saved state in that folder (a name is a folder
///   in the app's temporary directory) and runs the real server;
///   a scripted run without it shows the interface preview and starts nothing (tests pass a temporary folder).
/// - `-windowSize <width>x<height>` opens the main window at that size, kept inside the display's
///   visible area and no smaller than the app's minimum (debug builds; UI tests and screenshots).
/// - `-showsMenuBar YES` keeps a scripted run in the menu bar as a normal run does (UI tests of the menu
///   bar item); other scripted runs show no menu bar item and quit when their window closes.
///
/// With `-scenario` or `-frozenNow` the app ignores windows saved by an earlier run and the main
/// window does not keep its frame (`MainWindowPlacement`), so one run cannot move the window for
/// the next.
struct LaunchOptions {
    var scenario: DemoScenario = .empty
    var gallery = false
    var frozenNow: Date?
    var windowSize: CGSize?
    var mcpStateDirectory: URL?
    var showsMenuBar = false
    /// True when a test or screenshot run started the app (`-scenario` or `-frozenNow` given).
    var isScripted = false

    /// Whether the app owns the MCP server: always in a normal run, and in a scripted run only with a state folder.
    var runsMCPServer: Bool {
        !isScripted || mcpStateDirectory != nil
    }

    /// Whether the app shows its menu bar item and keeps running there when its window closes: always in a
    /// normal run, and in a scripted run only with `-showsMenuBar`.
    var keepsRunningInMenuBar: Bool {
        !isScripted || showsMenuBar
    }

    /// The live clock, or the frozen instant when `-frozenNow` was given.
    var clock: @Sendable () -> Date {
        if let frozenNow {
            return { frozenNow }
        }
        return { Date() }
    }

    /// The zone for times of day: the Mac's, or GMT with a frozen clock so screenshots and UI tests are stable.
    var displayTimeZone: TimeZone {
        frozenNow == nil ? .current : .gmt
    }

    static var current: LaunchOptions {
        LaunchOptions(arguments: ProcessInfo.processInfo.arguments)
    }

    init(arguments: [String]) {
        if let value = Self.value(for: "-scenario", in: arguments), let scenario = DemoScenario(rawValue: value) {
            self.scenario = scenario
        }
        if let value = Self.value(for: "-gallery", in: arguments) {
            gallery = ["yes", "true", "1"].contains(value.lowercased())
        }
        if let value = Self.value(for: "-showsMenuBar", in: arguments) {
            showsMenuBar = ["yes", "true", "1"].contains(value.lowercased())
        }
        if let value = Self.value(for: "-frozenNow", in: arguments) {
            frozenNow = ISO8601DateFormatter().date(from: value)
        }
        if let value = Self.value(for: "-mcpStateDirectory", in: arguments), !value.isEmpty {
            // A sandboxed app cannot write to a path the test chose, so a relative name is a folder
            // inside the app's own temporary directory.
            mcpStateDirectory = value.hasPrefix("/")
                ? URL(fileURLWithPath: value, isDirectory: true)
                : FileManager.default.temporaryDirectory.appendingPathComponent(value, isDirectory: true)
        }
        isScripted = arguments.contains("-scenario") || arguments.contains("-frozenNow")
        #if DEBUG
            if let value = Self.value(for: "-windowSize", in: arguments) {
                windowSize = Self.size(value)
            }
        #endif
    }

    /// "1440x900" as a size, or nil.
    static func size(_ text: String) -> CGSize? {
        let parts = text.lowercased().split(separator: "x")
        guard parts.count == 2, let width = Double(parts[0]), let height = Double(parts[1]),
              width > 0, height > 0 else { return nil }
        return CGSize(width: width, height: height)
    }

    private static func value(for flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }
}
