import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

struct ASCMappingTests {
    @Test(arguments: [
        ("READY_FOR_DISTRIBUTION", ReleaseStatus.live),
        ("WAITING_FOR_REVIEW", .waitingForReview),
        ("READY_FOR_REVIEW", .waitingForReview),
        ("ACCEPTED", .waitingForReview),
        ("PENDING_APPLE_RELEASE", .waitingForReview),
        ("PENDING_DEVELOPER_RELEASE", .waitingForReview),
        ("PROCESSING_FOR_DISTRIBUTION", .waitingForReview),
        ("WAITING_FOR_EXPORT_COMPLIANCE", .waitingForReview),
        ("IN_REVIEW", .inReview),
        ("PREPARE_FOR_SUBMISSION", .draft),
        ("REJECTED", .rejected),
        ("METADATA_REJECTED", .rejected),
        ("INVALID_BINARY", .rejected),
        ("DEVELOPER_REJECTED", .rejected)
    ])
    func mapsEveryListedState(state: String, expected: ReleaseStatus) {
        #expect(ASCMapping.releaseStatus(forState: state) == expected)
    }

    @Test(arguments: ["REPLACED_WITH_NEW_VERSION", "SOMETHING_NEW", ""])
    func ignoresStatesWithoutAStatus(state: String) {
        #expect(ASCMapping.releaseStatus(forState: state) == nil)
    }

    @Test func territoryCodesBecomeCountryNames() {
        #expect(ASCMapping.countryName(forTerritory: "TUR") == "Türkiye")
        #expect(ASCMapping.countryName(forTerritory: "USA") == "United States")
        #expect(ASCMapping.countryName(forTerritory: "ZZZ") == "ZZZ")
    }

    @Test func newestVersionPerPlatformByCreatedDate() {
        func version(_ id: String, _ platform: String, _ seconds: TimeInterval) -> ASCVersion {
            ASCVersion(id: id, versionString: id, platform: platform, state: "READY_FOR_DISTRIBUTION",
                       createdDate: Date(timeIntervalSince1970: seconds))
        }
        let latest = ASCMapping.latestVersionPerPlatform([
            version("a", "IOS", 100), version("b", "IOS", 300), version("c", "IOS", 200),
            version("d", "MAC_OS", 50)
        ])
        #expect(latest.map(\.id) == ["b", "d"])
        #expect(ASCMapping.latestVersionPerPlatform([]).isEmpty)
    }
}
