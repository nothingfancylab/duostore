import DuostoreCore
import Foundation

/// The arguments of one call, read with errors that name the parameter.
struct Arguments {
    private let members: [String: JSONValue]

    /// Null or a missing value means no arguments; anything else must be an object.
    init(_ value: JSONValue) throws {
        switch value {
        case .null: members = [:]
        case let .object(object): members = object
        default: throw ToolFailure("The arguments must be a JSON object.")
        }
    }

    /// Refuses the first key, in name order, that `tool` does not take, so a misspelt filter is never ignored.
    func onlyParameters(of tool: ToolDescriptor) throws {
        let allowed = tool.parameters
        guard let key = members.keys.sorted().first(where: { !allowed.contains($0) && $0 != "docHash" }) else { return }
        let use = allowed.isEmpty ? "It takes no parameters." : "Use: \(allowed.joined(separator: ", "))."
        throw ToolFailure("Parameter `\(key)` is not used by \(tool.name). \(use)", summary: "Unknown parameter")
    }

    private func present(_ key: String) -> JSONValue? {
        guard let value = members[key], value != .null else { return nil }
        return value
    }

    func string(_ key: String) throws -> String? {
        guard let value = present(key) else { return nil }
        guard let text = value.stringValue else { throw ToolFailure("Parameter `\(key)` must be a string.") }
        return text
    }

    func requiredString(_ key: String) throws -> String {
        guard let text = try string(key) else { throw ToolFailure("Parameter `\(key)` is required (a string).") }
        return text
    }

    /// A whole number; values outside `limits` are moved to the nearest limit.
    func int(_ key: String, default fallback: Int, limits: ClosedRange<Int>) throws -> Int {
        guard let value = present(key) else { return fallback }
        return try clamp(whole(value, key), limits)
    }

    /// A finite whole number as a Double, so values too large for `Int` still clamp.
    private func whole(_ value: JSONValue, _ key: String) throws -> Double {
        guard case let .number(number) = value, number.isFinite, number == number.rounded() else {
            throw ToolFailure("Parameter `\(key)` must be a whole number.")
        }
        return number
    }

    private func clamp(_ number: Double, _ limits: ClosedRange<Int>) -> Int {
        Int(min(max(number, Double(limits.lowerBound)), Double(limits.upperBound)))
    }

    func intList(_ key: String, limits: ClosedRange<Int>) throws -> [Int]? {
        guard let value = present(key) else { return nil }
        guard let items = value.arrayValue else {
            throw ToolFailure("Parameter `\(key)` must be a list of whole numbers.")
        }
        return try items.map { item in
            guard let number = item.intValue, limits.contains(number) else {
                throw ToolFailure(
                    "Parameter `\(key)` must hold whole numbers from \(limits.lowerBound) to \(limits.upperBound)."
                )
            }
            return number
        }
    }

    /// One of `choices` (by their text); the first is the default.
    func choice(_ key: String, _ choices: [String]) throws -> String {
        guard let value = present(key) else { return choices[0] }
        guard let text = value.stringValue, choices.contains(text) else {
            throw ToolFailure("Parameter `\(key)` must be one of: \(choices.joined(separator: ", ")).")
        }
        return text
    }

    func range() throws -> DateRangePreset {
        switch try choice("range", ["30D", "7D", "thisMonth"]) {
        case "7D": .last7Days
        case "thisMonth": .thisMonth
        default: .last30Days
        }
    }

    func store() throws -> StoreFilter {
        switch try choice("store", ["all", "appStore", "googlePlay"]) {
        case "appStore": .only(.appStore)
        case "googlePlay": .only(.googlePlay)
        default: .all
        }
    }

    /// The range, or nil when the parameter is left out.
    func optionalRange() throws -> DateRangePreset? {
        guard present("range") != nil else { return nil }
        return try range()
    }

    /// The store, or nil when the parameter is left out or "all": "all" restricts nothing.
    func optionalStore() throws -> Store? {
        guard present("store") != nil, case let .only(store) = try store() else { return nil }
        return store
    }

    /// The breakdown, or nil when the parameter is left out.
    func optionalBreakdown() throws -> ReportBreakdown? {
        guard present("breakdown") != nil else { return nil }
        return try ReportBreakdown(rawValue: choice("breakdown", ReportBreakdown.allCases.map(\.rawValue)))
    }

    func bool(_ key: String, default fallback: Bool) throws -> Bool {
        guard let value = present(key) else { return fallback }
        guard let flag = value.boolValue else { throw ToolFailure("Parameter `\(key)` must be true or false.") }
        return flag
    }
}

extension DateRangePreset {
    var argumentName: String {
        switch self {
        case .last7Days: "7D"
        case .last30Days: "30D"
        case .thisMonth: "thisMonth"
        }
    }

    var summaryLabel: String {
        switch self {
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .thisMonth: "This month"
        }
    }
}

extension StoreFilter {
    var argumentName: String {
        switch self {
        case .all: "all"
        case let .only(store): store.rawValue
        }
    }

    var summaryLabel: String {
        switch self {
        case .all: "all platforms"
        case let .only(store): store.displayName
        }
    }
}

func plural(_ count: Int, _ one: String, _ many: String? = nil) -> String {
    "\(count) \(count == 1 ? one : (many ?? one + "s"))"
}
