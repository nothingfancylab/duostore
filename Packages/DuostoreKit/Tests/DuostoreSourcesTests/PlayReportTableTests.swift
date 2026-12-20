@testable import DuostoreSources
import Foundation
import Testing

/// A Google Play report's text, whatever its encoding, split into columns found by name.
struct PlayReportTableTests {
    private static let text = "Order Number,Product Title,Item Price\r\nGPA.0000-0001,\"Coins, small\",9.99\r\n"

    private static func utf16(_ text: String, bigEndian: Bool, mark: Bool) -> Data {
        var data = Data(mark ? (bigEndian ? [0xFE, 0xFF] : [0xFF, 0xFE]) : [])
        for unit in text.utf16 {
            let pair = [UInt8(unit & 0xFF), UInt8(unit >> 8)]
            data.append(contentsOf: bigEndian ? pair.reversed() : pair)
        }
        return data
    }

    @Test(arguments: [
        utf16(text, bigEndian: false, mark: true), utf16(text, bigEndian: true, mark: true),
        utf16(text, bigEndian: false, mark: false), Data([0xEF, 0xBB, 0xBF]) + Data(text.utf8), Data(text.utf8)
    ])
    func everyEncodingGoogleMayUseReadsTheSame(_ data: Data) throws {
        let table = try PlayReportTable(data)
        #expect(table.rows.count == 1)
        #expect(table.value("Product Title", in: table.rows[0]) == "Coins, small")
        #expect(table.value("item price", in: table.rows[0]) == "9.99")
    }

    @Test func columnsAreFoundByNameWhateverTheirOrderOrNumber() throws {
        let table = try PlayReportTable(Data("Extra, ITEM PRICE ,Order Number\nx,1.50,GPA.1\n".utf8))
        #expect(table.value("Item Price", in: table.rows[0]) == "1.50")
        #expect(table.value("Order Number", in: table.rows[0]) == "GPA.1")
        #expect(table.value("Missing", in: table.rows[0]) == nil)
        #expect(table.names == ["Extra", "ITEM PRICE", "Order Number"])
        #expect(table.has("order number"))
        #expect(!table.has("missing"))
    }

    @Test func aShortLineHasNoValueForTheColumnsItLacks() throws {
        let table = try PlayReportTable(Data("A,B,C\n1,2\n".utf8))
        #expect(table.value("B", in: table.rows[0]) == "2")
        #expect(table.value("C", in: table.rows[0]) == nil)
    }

    @Test func emptyOrUndecodableDataIsABadResponse() {
        #expect(throws: SourceError.badResponse) { try PlayReportTable(Data()) }
        #expect(throws: SourceError.badResponse) { try PlayReportTable(Data([0xC3, 0x28, 0x0A])) }
    }
}
