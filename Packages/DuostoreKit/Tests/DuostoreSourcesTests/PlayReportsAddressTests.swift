@testable import DuostoreSources
import Foundation
import Testing

/// The reports address as Play Console's "Copy Cloud Storage URI" gives it, or as a bare bucket name.
struct PlayReportsAddressTests {
    @Test(arguments: [
        "gs://pubsite_prod_0123456789/sales/", "  gs://pubsite_prod_0123456789/earnings  ", "pubsite_prod_0123456789",
        "gs://pubsite_prod_0123456789", "GS://pubsite_prod_0123456789/stats/installs/"
    ])
    func theBucketIsTakenFromAnyCopiedAddress(_ text: String) throws {
        #expect(try GooglePlayCredentials.reportsBucket(text) == "pubsite_prod_0123456789")
    }

    @Test func theOlderBucketPrefixIsAccepted() throws {
        #expect(try GooglePlayCredentials
            .reportsBucket("gs://pubsite_prod_rev_0123456789/") == "pubsite_prod_rev_0123456789")
    }

    @Test func anEmptyAddressMeansNoReports() throws {
        #expect(try GooglePlayCredentials.reportsBucket("") == nil)
        #expect(try GooglePlayCredentials.reportsBucket("   ") == nil)
    }

    @Test(arguments: [
        "https://play.google.com/console", "gs://my-bucket/sales/", "pubsite_prod_", "pubsite_prod_01 23",
        "gs:///sales/", "pubsite_prod_0123456789?alt=media", "gs://PUBSITE_PROD_0123/"
    ])
    func anythingElseIsRefusedWithWhereToCopyIt(_ text: String) {
        #expect(throws: GooglePlayCredentials.notAReportsAddress) {
            try GooglePlayCredentials.reportsBucket(text)
        }
    }
}
