import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Which versions of an app are listed when one is on the store and a newer one is on its way.
struct ASCListingTests {
    @Test func aVersionInPreparationDoesNotHideTheLiveOne() {
        func version(_ name: String, _ state: String, _ seconds: TimeInterval) -> ASCVersion {
            ASCVersion(id: name, versionString: name, platform: "IOS", state: state,
                       createdDate: Date(timeIntervalSince1970: seconds))
        }
        let draft = ASCConnector.listings([
            version("1.1", "PREPARE_FOR_SUBMISSION", 300), version("1.0", "READY_FOR_DISTRIBUTION", 200),
            version("0.9", "REPLACED_WITH_NEW_VERSION", 100)
        ])
        #expect(draft.listings == [
            StoreListing(store: .appStore, version: "1.0", status: .live),
            StoreListing(store: .appStore, version: "1.1", status: .draft)
        ])
        // The previous version is the one before the live one, not the live one itself.
        #expect(draft.previous == "0.9")
        // What the sidebar and the pulse row read: the app is live, the draft does not outrank it.
        let app = AppSummary(
            id: AppID(rawValue: "1"),
            name: "App",
            tint: .lime,
            listings: draft.listings,
            isPinned: true
        )
        #expect(app.worstStatus == StatusSentence(level: .ok, sentence: "live on App Store"))
        let rejected = ASCConnector.listings([
            version("1.4", "REJECTED", 300), version("1.3", "READY_FOR_DISTRIBUTION", 200)
        ])
        #expect(rejected.listings.map(\.status) == [.live, .rejected])
        #expect(rejected.previous == nil)
        // An older version that is not live adds nothing next to the live one.
        let liveNewest = ASCConnector.listings([
            version("2.0", "READY_FOR_DISTRIBUTION", 300), version("1.9", "DEVELOPER_REJECTED", 200)
        ])
        #expect(liveNewest.listings == [StoreListing(store: .appStore, version: "2.0", status: .live)])
    }
}
