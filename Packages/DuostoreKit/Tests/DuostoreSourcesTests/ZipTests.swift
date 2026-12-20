@testable import DuostoreSources
import Foundation
import Testing

/// Reading the one CSV file of a Google Play report archive.
struct ZipTests {
    private static let csv = Data("Order Number,Item Price\nGPA.0000-0000-0000-00001,9.99\n".utf8)

    @Test func aDeflatedCSVEntryIsInflated() throws {
        let archive = ZipFixtures.archive([ZipFixtures.Entry(name: "salesreport_202601.csv", contents: Self.csv)])
        #expect(try Zip.firstFile(in: archive, extension: "csv", maxBytes: 1024) == Self.csv)
    }

    @Test func aStoredEntryIsReadAsItIs() throws {
        let entry = ZipFixtures.Entry(name: "report.csv", contents: Self.csv, deflate: false)
        #expect(try Zip.firstFile(in: ZipFixtures.archive([entry]), extension: "csv", maxBytes: 1024) == Self.csv)
    }

    @Test func theFirstEntryWithTheExtensionIsChosenWhateverItsCase() throws {
        let archive = ZipFixtures.archive([
            ZipFixtures.Entry(name: "readme.txt", contents: Data("not this".utf8)),
            ZipFixtures.Entry(name: "EARNINGS.CSV", contents: Self.csv)
        ])
        #expect(try Zip.firstFile(in: archive, extension: "csv", maxBytes: 1024) == Self.csv)
    }

    @Test func anArchiveWithoutSuchAnEntryIsRefused() {
        let archive = ZipFixtures.archive([ZipFixtures.Entry(name: "readme.txt", contents: Self.csv)])
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: archive, extension: "csv", maxBytes: 1024)
        }
    }

    @Test func aWrongChecksumIsRefused() {
        let entry = ZipFixtures.Entry(name: "report.csv", contents: Self.csv, crc: 0x1234_5678)
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: ZipFixtures.archive([entry]), extension: "csv", maxBytes: 1024)
        }
    }

    @Test func anEntryLargerThanTheLimitIsRefused() {
        let large = Data(repeating: 0x41, count: 4096)
        let archive = ZipFixtures.archive([ZipFixtures.Entry(name: "report.csv", contents: large)])
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: archive, extension: "csv", maxBytes: 1024)
        }
    }

    @Test func dataThatIsNotAnArchiveIsRefused() {
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: Self.csv, extension: "csv", maxBytes: 1024)
        }
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: Data(), extension: "csv", maxBytes: 1024)
        }
    }

    @Test func aTruncatedArchiveIsRefused() {
        let archive = ZipFixtures.archive([ZipFixtures.Entry(name: "report.csv", contents: Self.csv)])
        var cut = archive
        cut.removeSubrange(10 ..< 30)
        #expect(throws: SourceError.badResponse) {
            try Zip.firstFile(in: cut, extension: "csv", maxBytes: 1024)
        }
    }
}
