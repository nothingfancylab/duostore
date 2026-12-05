import Foundation

/// Hand-written reference rates files in the European Central Bank's layout, with invented rates chosen
/// so that conversions come out exact.
enum RatesFixtures {
    static let path = "/stats/eurofxref/eurofxref-daily.xml"

    static let rates: [(String, String)] = [("USD", "1.25"), ("JPY", "160"), ("GBP", "0.8"), ("TRY", "40")]

    /// A whole file; `time` nil leaves the date out.
    static func file(time: String? = "2026-12-01", rates: [(String, String)] = rates) -> Data {
        let lines = rates.map { "\t\t\t<Cube currency='\($0.0)' rate='\($0.1)'/>" }.joined(separator: "\n")
        let open = time.map { "<Cube time='\($0)'>" } ?? "<Cube>"
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <gesmes:Envelope xmlns:gesmes="http://www.gesmes.org/xml/2002-08-01" \
        xmlns="http://www.ecb.int/vocabulary/2002-08-01/eurofxref">
        \t<gesmes:subject>Reference rates</gesmes:subject>
        \t<gesmes:Sender>
        \t\t<gesmes:name>Invented Sender</gesmes:name>
        \t</gesmes:Sender>
        \t<Cube>
        \t\t\(open)
        \(lines)
        \t\t</Cube>
        \t</Cube>
        </gesmes:Envelope>
        """.utf8)
    }
}
