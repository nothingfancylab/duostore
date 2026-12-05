import DuostoreCore
import Foundation

/// Pure mappings from App Store Connect values to Core values.
public enum ASCMapping {
    /// `appVersionState` to the status shown for a listing. `nil` means the state does not give one
    /// (a replaced version, or a value this app does not know).
    public static func releaseStatus(forState state: String) -> ReleaseStatus? {
        switch state {
        case "READY_FOR_DISTRIBUTION":
            .live
        case "WAITING_FOR_REVIEW", "READY_FOR_REVIEW", "ACCEPTED", "PROCESSING_FOR_DISTRIBUTION",
             "WAITING_FOR_EXPORT_COMPLIANCE":
            .waitingForReview
        case _ where state.hasPrefix("PENDING_"):
            .waitingForReview
        case "PREPARE_FOR_SUBMISSION":
            .draft
        case "IN_REVIEW":
            .inReview
        case "REJECTED", "METADATA_REJECTED", "INVALID_BINARY", "DEVELOPER_REJECTED":
            .rejected
        default:
            nil
        }
    }

    /// Three-letter territory code to its English country name; the code itself when it is unknown.
    public static func countryName(forTerritory code: String) -> String {
        Locale(identifier: "en_US").localizedString(forRegionCode: code) ?? code
    }

    /// The newest version of each platform by `createdDate`, in order of first appearance of the platform.
    public static func latestVersionPerPlatform(_ versions: [ASCVersion]) -> [ASCVersion] {
        var order: [String] = []
        var newest: [String: ASCVersion] = [:]
        for version in versions {
            if let current = newest[version.platform] {
                if version.createdDate > current.createdDate {
                    newest[version.platform] = version
                }
            } else {
                order.append(version.platform)
                newest[version.platform] = version
            }
        }
        return order.compactMap { newest[$0] }
    }
}
