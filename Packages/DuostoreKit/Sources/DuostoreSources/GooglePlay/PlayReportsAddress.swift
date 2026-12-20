import DuostoreCore
import Foundation

/// The reports address: the Cloud Storage bucket where Play Console keeps the developer account's reports.
/// Play Console gives it as a `gs://` URI ("Copy Cloud Storage URI" under Download reports); the bucket's name
/// cannot be worked out from the account, so the person pastes it.
extension GooglePlayCredentials {
    static let bucketPrefix = "pubsite_prod_"

    public static let notAReportsAddress = SourceFailure(
        "This is not a reports address. In Play Console › Download reports › Financial, choose “Copy Cloud "
            + "Storage URI” and paste it; it starts with gs://pubsite_prod_."
    )

    /// The bucket of a copied address with any path after it, or of a bare bucket name; nil for empty text.
    /// Only lower-case letters, digits and `_` after `pubsite_prod_` are taken, so nothing else can reach a
    /// request path.
    static func bucket(fromAddress text: String) throws -> String? {
        var rest = Substring(text.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !rest.isEmpty else { return nil }
        if rest.lowercased().hasPrefix("gs://") {
            rest = rest.dropFirst(5)
        }
        let bucket = String(rest.prefix { $0 != "/" })
        let name = bucket.utf8.dropFirst(bucketPrefix.utf8.count)
        guard bucket.hasPrefix(bucketPrefix), !name.isEmpty,
              name.allSatisfy({ (0x61 ... 0x7A).contains($0) || (0x30 ... 0x39).contains($0) || $0 == 0x5F })
        else { throw notAReportsAddress }
        return bucket
    }
}
