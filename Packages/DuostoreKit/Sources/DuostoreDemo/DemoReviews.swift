import DuostoreCore
import Foundation

/// A language, country and invented text for generated stress reviews.
private struct BulkText {
    let language: String
    let country: String
    let body: String
    let translation: String?

    init(_ language: String, _ country: String, _ body: String, _ translation: String?) {
        self.language = language
        self.country = country
        self.body = body
        self.translation = translation
    }
}

/// One hand-written review. Every text and handle is invented.
private struct ReviewSeed {
    let app: String
    let store: Store
    let stars: Int
    let language: String
    let country: String
    let daysAgo: Int
    let body: String
    let translation: String?
    let replied: Bool

    init(
        _ app: String, _ store: Store, _ stars: Int, _ language: String, _ country: String, _ daysAgo: Int,
        _ body: String, _ translation: String? = nil, replied: Bool
    ) {
        self.app = app
        self.store = store
        self.stars = stars
        self.language = language
        self.country = country
        self.daysAgo = daysAgo
        self.body = body
        self.translation = translation
        self.replied = replied
    }
}

private let seeds: [ReviewSeed] = [
    // Waiting for a reply: 5 on the App Store, 7 on Google Play.
    ReviewSeed("plumeroot", .appStore, 1, "English", "United States", 1,
               "Since the update my widgets are blank every morning.", replied: false),
    ReviewSeed("plumeroot", .googlePlay, 4, "German", "Germany", 2,
               "Gute App, aber die Suche ist manchmal langsam.", "Good app, but search is sometimes slow.",
               replied: false),
    ReviewSeed("nimblefig", .appStore, 2, "English", "United Kingdom", 3,
               "Crashes when I add a third reminder to the same day.", replied: false),
    ReviewSeed("kiln-timer", .googlePlay, 2, "Turkish", "Türkiye", 2,
               "Zamanlayıcı arka planda duruyor.", "The timer stops in the background.", replied: false),
    ReviewSeed("kiln-timer", .appStore, 5, "Japanese", "Japan", 4,
               "シンプルで使いやすいです。", "Simple and easy to use.", replied: false),
    ReviewSeed("oddfern", .appStore, 3, "English", "Canada", 5,
               "Nice idea, but the trail labels overlap when I zoom out.", replied: false),
    ReviewSeed("mapwren", .googlePlay, 1, "English", "Australia", 1,
               "Offline maps vanished after I moved to a new phone.", replied: false),
    ReviewSeed("quillbird", .googlePlay, 1, "Turkish", "Türkiye", 1,
               "Son güncellemeden sonra açılmıyor.", "It does not open since the last update.", replied: false),
    ReviewSeed("quillbird", .googlePlay, 2, "German", "Austria", 3,
               "Seit dem Update verliere ich meine Entwürfe.", "Since the update I lose my drafts.",
               replied: false),
    ReviewSeed("quillbird", .googlePlay, 1, "English", "United States", 5,
               "The keyboard covers the text box on my tablet.", replied: false),
    ReviewSeed("marrow-fit", .appStore, 4, "Japanese", "Japan", 6,
               "記録が見やすくなりました。グラフをもっと増やしてほしい。",
               "Records are easier to read now. I would like more charts.", replied: false),
    ReviewSeed("marrow-fit", .googlePlay, 2, "English", "United Kingdom", 2,
               "Syncing a workout to my watch fails every time.", replied: false),
    // Already replied.
    ReviewSeed("plumeroot", .appStore, 5, "English", "United States", 8,
               "Finally a notes app that syncs quickly.", replied: true),
    ReviewSeed("plumeroot", .appStore, 4, "Japanese", "Japan", 10,
               "メモの整理がとても楽になりました。", "Organizing notes became much easier.", replied: true),
    ReviewSeed("plumeroot", .googlePlay, 5, "Turkish", "Türkiye", 12,
               "Harika bir uygulama, çok teşekkürler.", "A great app, thank you very much.", replied: true),
    ReviewSeed("plumeroot", .googlePlay, 2, "English", "United States", 15,
               "Export to PDF cuts off the last page.", replied: true),
    ReviewSeed("plumeroot", .appStore, 3, "German", "Germany", 18,
               "Ordentlich, aber Schlagwörter fehlen mir noch.", "Decent, but I still miss tags.", replied: true),
    ReviewSeed("nimblefig", .appStore, 5, "English", "Canada", 9,
               "I love the gentle reminders.", replied: true),
    ReviewSeed("nimblefig", .googlePlay, 4, "German", "Germany", 11,
               "Praktisch und übersichtlich.", "Practical and clear.", replied: true),
    ReviewSeed("nimblefig", .appStore, 1, "Japanese", "Japan", 20,
               "通知が来ないことがあります。", "Sometimes notifications do not arrive.", replied: true),
    ReviewSeed("kiln-timer", .appStore, 5, "English", "United Kingdom", 8,
               "Perfect for timing glaze firings.", replied: true),
    ReviewSeed("kiln-timer", .googlePlay, 4, "Turkish", "Türkiye", 14,
               "Çok kullanışlı, reklamlar biraz fazla.", "Very handy, the ads are a bit much.", replied: true),
    ReviewSeed("kiln-timer", .googlePlay, 3, "English", "United States", 16,
               "I would like more alarm sounds.", replied: true),
    ReviewSeed("kiln-timer", .appStore, 2, "German", "Germany", 22,
               "Der Alarm ist zu leise.", "The alarm is too quiet.", replied: true),
    ReviewSeed("oddfern", .appStore, 5, "English", "United States", 9,
               "Beautiful trail cards and clear directions.", replied: true),
    ReviewSeed("oddfern", .googlePlay, 4, "Japanese", "Japan", 13,
               "散歩コースを探すのに便利です。", "Handy for finding walking routes.", replied: true),
    ReviewSeed("oddfern", .googlePlay, 2, "Turkish", "Türkiye", 19,
               "Konum bazen yanlış gösteriliyor.", "The location is sometimes shown wrong.", replied: true),
    ReviewSeed("oddfern", .appStore, 4, "English", "Australia", 25,
               "Great for weekend walks.", replied: true),
    ReviewSeed("mapwren", .googlePlay, 5, "English", "United Kingdom", 8,
               "The offline mode saved my trip.", replied: true),
    ReviewSeed("mapwren", .googlePlay, 4, "German", "Germany", 12,
               "Gute Karten, schnelle Suche.", "Good maps, fast search.", replied: true),
    ReviewSeed("mapwren", .googlePlay, 3, "Turkish", "Türkiye", 17,
               "Fena değil ama pil tüketimi yüksek.", "Not bad, but battery use is high.", replied: true),
    ReviewSeed("mapwren", .googlePlay, 5, "Japanese", "Japan", 23,
               "旅行中に大活躍しました。", "It was very useful during my trip.", replied: true),
    ReviewSeed("quillbird", .appStore, 5, "English", "United States", 9,
               "The calmest writing app I have used.", replied: true),
    ReviewSeed("quillbird", .appStore, 4, "German", "Germany", 15,
               "Schöne Schrift, angenehmer Fokusmodus.", "Nice font, pleasant focus mode.", replied: true),
    ReviewSeed("quillbird", .googlePlay, 4, "English", "Canada", 16,
               "Good app, I write every morning now.", replied: true),
    ReviewSeed("marrow-fit", .appStore, 5, "English", "United States", 8,
               "Simple plans that actually fit my week.", replied: true),
    ReviewSeed("marrow-fit", .googlePlay, 3, "Turkish", "Türkiye", 11,
               "Antrenmanlar iyi ama Türkçe dil desteği eksik.",
               "The workouts are good, but Turkish language support is missing.", replied: true),
    ReviewSeed("marrow-fit", .appStore, 4, "English", "United Kingdom", 14,
               "Clear progress charts.", replied: true),
    ReviewSeed("marrow-fit", .googlePlay, 5, "German", "Germany", 21,
               "Motiviert mich jeden Tag.", "Motivates me every day.", replied: true),
    ReviewSeed("nimblefig", .googlePlay, 3, "English", "United States", 27,
               "Does the job. A home screen widget would help.", replied: true)
]

private let adjectives = ["quiet", "amber", "swift", "mossy", "lucky", "sunny", "misty", "brave"]
private let nouns = ["otter", "finch", "maple", "comet", "pebble"]

enum DemoReviews {
    static func sample(now: Date, apps: [DemoApp], generator: inout SeededGenerator) -> [Review] {
        seeds.enumerated().map { index, seed in
            let hours = 6 + generator.index(below: 14)
            return review(seed, index: index, now: now, apps: apps, hourOffset: hours)
        }
    }

    /// One 4,000-character review and one right-to-left review, both waiting for a reply.
    static func stressExtras(now: Date, apps: [DemoApp]) -> [Review] {
        let sentence = "This is a very long review written to check how the card wraps and scrolls. "
        let long = String(String(repeating: sentence, count: 4000 / sentence.count + 1).prefix(4000))
        let extras = [
            ReviewSeed("long-name", .appStore, 2, "English", "United States", 1, long, replied: false),
            ReviewSeed("kiln-timer", .googlePlay, 3, "Arabic", "Egypt", 2,
                       "التطبيق رائع لكن المزامنة بطيئة أحياناً.",
                       "The app is great, but syncing is sometimes slow.", replied: false)
        ]
        return extras.enumerated().map { index, seed in
            review(seed, index: seeds.count + index, now: now, apps: apps, hourOffset: 9)
        }
    }

    /// `count` generated reviews spread over every app and its stores and the last 90 days;
    /// about one in four waits for a reply. Texts are invented.
    static func stressBulk(now: Date, apps: [DemoApp], count: Int) -> [Review] {
        let texts: [BulkText] = [
            BulkText("English", "United States", "Works well, but the widget could refresh more often.", nil),
            BulkText("English", "United Kingdom", "Lost my settings after the update.", nil),
            BulkText(
                "German",
                "Germany",
                "Läuft stabil, aber die Suche ist langsam.",
                "Runs stable, but search is slow."
            ),
            BulkText("Turkish", "Türkiye", "Güzel uygulama, karanlık mod eksik.", "Nice app, dark mode is missing."),
            BulkText("Japanese", "Japan", "使いやすいですが、同期が遅いです。", "Easy to use, but syncing is slow."),
            BulkText("Arabic", "Egypt", "تطبيق جميل لكنه يتوقف أحياناً.", "A nice app, but it sometimes stops.")
        ]
        let base = seeds.count + 2
        return (0 ..< count).map { index in
            let app = apps[index % apps.count]
            let stores = app.summary.listings.map(\.store)
            let store = stores[(index / apps.count) % max(stores.count, 1)]
            let text = texts[(index / 3) % texts.count]
            let seed = ReviewSeed(
                app.summary.id.rawValue, store, 1 + (index * 7) % 5, text.language, text.country, 1 + index % 89,
                text.body, text.translation, replied: index % 4 != 0
            )
            return review(seed, index: base + index, now: now, apps: apps, hourOffset: index % 24)
        }
    }

    private static func review(
        _ seed: ReviewSeed, index: Int, now: Date, apps: [DemoApp], hourOffset: Int
    ) -> Review {
        let app = apps.first { $0.summary.id.rawValue == seed.app }
        let today = DemoCalendar.calendar.startOfDay(for: now)
        let date = today.addingTimeInterval(Double(-seed.daysAgo * 86400 + hourOffset * 3600))
        let author = adjectives[index % adjectives.count] + "_" + nouns[index % nouns.count]
        let reply = seed.replied
            ? ReviewReply(text: replyText(stars: seed.stars), date: date.addingTimeInterval(86400), viaMCP: false)
            : nil
        return Review(
            id: ReviewID(rawValue: "review-\(index + 1)"),
            app: AppID(rawValue: seed.app),
            store: seed.store,
            version: app?.liveVersion ?? "1.0",
            country: seed.country,
            language: seed.language,
            stars: seed.stars,
            author: author,
            date: date,
            title: seed.store == .appStore ? title(stars: seed.stars) : nil,
            body: seed.body,
            translation: seed.translation,
            reply: reply,
            state: seed.replied ? .replied : .needsReply
        )
    }

    private static func title(stars: Int) -> String {
        switch stars {
        case 5: "Love it"
        case 4: "Really good"
        case 3: "Pretty good"
        default: "Needs work"
        }
    }

    private static func replyText(stars: Int) -> String {
        switch stars {
        case 4...: "Thank you for the kind words. We are glad it helps."
        case 3: "Thanks for the feedback. We have noted your suggestion for a coming update."
        default: "Sorry about this. A fix is on its way in the next update."
        }
    }
}
