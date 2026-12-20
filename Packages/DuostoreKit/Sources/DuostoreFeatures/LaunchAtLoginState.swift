/// Where the system's login item for Duostore stands. Mirrors `SMAppService.Status`; the app maps one
/// onto the other, because the package never imports ServiceManagement.
public enum LaunchAtLoginStatus: Sendable {
    case enabled
    case notRegistered
    case requiresApproval
    case notFound
}

/// What the "Launch at login" row in Settings shows: the switch, the line under it, and whether to offer
/// a shortcut to System Settings. The switch always shows the status read back from the system.
public struct LaunchAtLoginState: Equatable, Sendable {
    public var status: LaunchAtLoginStatus
    /// Why the last change failed, if it did.
    public var error: String?

    public init(status: LaunchAtLoginStatus, error: String? = nil) {
        self.status = status
        self.error = error
    }

    public var isOn: Bool {
        status == .enabled
    }

    public var footer: String {
        if let error {
            return "Launch at login could not be changed: \(error)"
        }
        switch status {
        case .enabled:
            return "Duostore starts in the menu bar when you log in."
        case .notRegistered:
            return "When on, Duostore starts in the menu bar when you log in."
        case .requiresApproval:
            return "Allow Duostore in System Settings › General › Login Items."
        case .notFound:
            return "Launch at login is not available for this copy of Duostore."
        }
    }

    public var showsOpenLoginItems: Bool {
        error == nil && status == .requiresApproval
    }
}
