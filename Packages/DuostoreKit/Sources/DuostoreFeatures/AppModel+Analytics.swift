import DuostoreCore
import Foundation

/// "Turn On Analytics Reports…": the one action that creates analytics report requests in App Store Connect.
public extension AppModel {
    static let analyticsRequestFailure = "Analytics reports could not be turned on. Try again."

    /// True when the button can do something: the person's own data shows and sources can be changed.
    var canRequestAnalytics: Bool {
        connections != nil && isShowingOwnData
    }

    /// Creates the report requests after the person confirmed, then reloads. Does nothing on sample data or
    /// while a request is on its way. A failure is left in `analyticsRequestError`.
    func requestAnalytics() async {
        guard let connections, isShowingOwnData, !isRequestingAnalytics else { return }
        isRequestingAnalytics = true
        defer { isRequestingAnalytics = false }
        do {
            _ = try await connections.requestAnalytics()
            analyticsRequestError = nil
        } catch let failure as SourceFailure {
            analyticsRequestError = failure.message
        } catch {
            analyticsRequestError = Self.analyticsRequestFailure
        }
        await reload()
    }
}
