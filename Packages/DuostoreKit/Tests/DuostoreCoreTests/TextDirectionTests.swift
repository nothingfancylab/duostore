@testable import DuostoreCore
import Testing

struct TextDirectionTests {
    @Test func latinIsLeftToRight() {
        #expect(TextDirection.of("Since the update") == .leftToRight)
        #expect(TextDirection.of("シンプル") == .leftToRight)
    }

    @Test func arabicAndHebrewAreRightToLeft() {
        #expect(TextDirection.of("التطبيق رائع") == .rightToLeft)
        #expect(TextDirection.of("האפליקציה מצוינת") == .rightToLeft)
    }

    @Test func digitsAndPunctuationAreSkipped() {
        #expect(TextDirection.of("5/5 !!! التطبيق رائع") == .rightToLeft)
        #expect(TextDirection.of("٣ نجوم") == .rightToLeft)
        // Arabic-Indic digits are not letters: the first letter decides.
        #expect(TextDirection.of("٣ stars") == .leftToRight)
        #expect(TextDirection.of("2024 — great") == .leftToRight)
    }

    @Test func textWithoutLettersIsLeftToRight() {
        #expect(TextDirection.of("") == .leftToRight)
        #expect(TextDirection.of("123 !?") == .leftToRight)
    }
}
