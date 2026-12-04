import DuostoreCore
import Testing

struct LanguageTests {
    @Test func namesUseEnglishWithFallback() {
        #expect(Format.languageName("de") == "German")
        #expect(Format.languageName("German") == "German")
        #expect(Format.languageName("xx") == "xx")
    }

    @Test func queryLanguageMatchesTheSameDisplayName() {
        let german = ReviewQuery(store: .all, view: .all, language: "German")
        #expect(german.matchesLanguage("German"))
        #expect(german.matchesLanguage("de"))
        #expect(!german.matchesLanguage("Turkish"))
        #expect(ReviewQuery(store: .all, view: .all, language: "de").matchesLanguage("German"))
        #expect(ReviewQuery(store: .all, view: .all).matchesLanguage("anything"))
    }
}
