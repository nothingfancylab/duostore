@testable import DuostoreSources
import Foundation

/// Invented Google Play statistics files, with the columns Google's help page documents, and their listings.
enum PlayStatsFixtures {
    static let bucket = "pubsite_prod_0123456789"
    static let listPath = "/storage/v1/b/\(bucket)/o"

    static let installColumns = "Current Device Installs,Installs on active devices,Daily Device Installs,"
        + "Daily Device Uninstalls,Daily Device Upgrades,Current User Installs,Total User Installs,"
        + "Daily User Installs,Daily User Uninstalls"
    static let ratingColumns = "Daily Average Rating,Total Average Rating"
    static let crashColumns = "Daily Crashes,Daily ANRs"

    static func installsHeader(_ dimension: String) -> String {
        "Date,Package Name,\(dimension),\(installColumns)"
    }

    static func ratingsHeader(_ dimension: String?) -> String {
        "Date,Package Name," + (dimension.map { "\($0)," } ?? "") + ratingColumns
    }

    static func crashesHeader(_ dimension: String) -> String {
        "Date,Package Name,\(dimension),\(crashColumns)"
    }

    /// The columns that are not read have values of their own (900 and up), so reading a wrong one shows.
    static func installsLine(
        _ day: String, _ key: String, installs: Int, uninstalls: Int = 0, active: Int = 0, users: Int = 0,
        package: String = "com.example.app"
    ) -> String {
        "\(day),\(package),\(key),901,\(active),\(installs),\(uninstalls),902,903,904,\(users),905"
    }

    static func csv(_ lines: [String]) -> Data {
        Data(lines.joined(separator: "\n").utf8)
    }

    static func utf16(_ lines: [String]) -> Data {
        Data([0xFF, 0xFE]) + (lines.joined(separator: "\r\n").data(using: .utf16LittleEndian) ?? Data())
    }

    static func name(_ kind: String, _ month: Int, _ dimension: String, package: String = "com.example.app") -> String {
        "stats/\(kind)/\(kind)_\(package)_\(month)_\(dimension).csv"
    }

    /// A Cloud Storage list with each name's generation, if it has one.
    static func listing(_ files: [(name: String, generation: String?)]) -> Data {
        GooglePlayFixtures.data([
            "items": files.map { file in
                ["name": file.name, "size": "100"].merging(
                    file.generation.map { ["generation": $0] } ?? [:], uniquingKeysWith: { first, _ in first }
                )
            }
        ])
    }

    /// Lists `names` for one kind and package; every one has the generation `generation`.
    static func scriptListing(
        _ transport: ScriptedTransport, _ kind: String, _ names: [String] = [], package: String = "com.example.app",
        generation: String? = "1"
    ) {
        transport.enqueue(path: listPath, query: ["prefix": "stats/\(kind)/\(kind)_\(package)_"],
                          body: listing(names.map { ($0, generation) }))
    }

    static func scriptFile(_ transport: ScriptedTransport, _ name: String, _ body: Data) {
        transport.enqueue(path: listPath + "/" + name, query: ["alt": "media"], body: body)
    }

    /// No statistics file of any kind for `package`.
    static func scriptNoStats(_ transport: ScriptedTransport, package: String = "com.example.app") {
        for kind in ["installs", "ratings", "crashes"] {
            scriptListing(transport, kind, package: package)
        }
    }
}
