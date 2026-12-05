import Foundation

/// Which tools are switched on.
public protocol ToolSettings: Sendable {
    func isOn(_ tool: String) async -> Bool
    func setOn(_ tool: String, _ isOn: Bool) async throws
}

/// Keeps the choices in memory. Tools start at their catalogue default; `read_doc` is always on.
public actor InMemoryToolSettings: ToolSettings {
    private var choices: [String: Bool] = [:]

    public init() {}

    public func isOn(_ tool: String) async -> Bool {
        guard let descriptor = ToolCatalog.all.first(where: { $0.name == tool }) else { return false }
        if tool == ToolCatalog.alwaysOn {
            return true
        }
        return choices[tool] ?? descriptor.defaultOn
    }

    public func setOn(_ tool: String, _ isOn: Bool) async throws {
        guard tool != ToolCatalog.alwaysOn, ToolCatalog.all.contains(where: { $0.name == tool }) else { return }
        choices[tool] = isOn
    }
}
