import DuostoreCore
import Foundation
import Testing

struct SearchFoldTests {
    @Test func foldsCaseAndDiacritics() {
        #expect("Café".searchFolded == "cafe")
        #expect("Férn".searchFolded == "fern")
        #expect("ODDFERN".searchFolded == "oddfern")
        #expect("Zamanlayıcı Ärger".searchFolded == "zamanlayici arger")
    }

    @Test func trimsAndCollapsesWhitespace() {
        #expect("  FERN ".searchFolded == "fern")
        #expect("trail \t  labels\n".searchFolded == "trail labels")
        #expect("   ".searchFolded == "")
    }

    @Test func dottedCapitalIFoldsToPlainI() {
        let folded = "İstanbul".searchFolded
        #expect(folded.hasPrefix("i"))
        // No combining dot (U+0307) may survive the fold, whatever the user's locale.
        #expect(folded.unicodeScalars.map(\.value) == "istanbul".unicodeScalars.map(\.value))
    }

    @Test func dotlessIFoldsToPlainI() {
        #expect("ılık".searchFolded == "ilik")
        #expect("IŞIK".searchFolded == "isik")
    }

    @Test func foldsWidth() {
        #expect("ＦＥＲＮ１".searchFolded == "fern1")
    }
}
