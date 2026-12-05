import DuostoreCore
import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

struct SingleKeyShortcutTests {
    private typealias Shortcut = SingleKeyShortcut

    private func state(
        text: Bool = false, filters: Bool = true, sheet: Bool = false, onReviews: Bool = false
    ) -> Shortcut.State {
        Shortcut.State(
            textHasFocus: text, filtersEnabled: filters, isConnectSheetPresented: sheet, isOnReviews: onReviews
        )
    }

    private func decide(
        _ characters: String, _ modifiers: Shortcut.Modifiers = [], isRepeat: Bool = false,
        in state: Shortcut.State
    ) -> Shortcut.Decision {
        Shortcut.decide(characters: characters, modifiers: modifiers, isRepeat: isRepeat, state: state)
    }

    @Test func eachKeyMapsToItsAction() {
        #expect(decide("1", in: state()) == .run(.overview))
        #expect(decide("2", in: state()) == .run(.reviews))
        #expect(decide("A", .shift, in: state()) == .run(.appStoreOnly))
        #expect(decide("G", .shift, in: state()) == .run(.googlePlayOnly))
        #expect(decide("d", in: state()) == .run(.cycleRange))
    }

    @Test func otherKeysPass() {
        #expect(decide("a", in: state()) == .pass)
        #expect(decide("D", .shift, in: state()) == .pass)
        #expect(decide("!", .shift, in: state()) == .pass)
        #expect(decide("3", in: state()) == .pass)
        #expect(decide("", in: state()) == .pass)
        #expect(decide("12", in: state()) == .pass)
        #expect(Shortcut.decide(characters: nil, modifiers: [], isRepeat: false, state: state()) == .pass)
    }

    @Test func withoutDataTheFilterKeysPassAndNavigationRuns() {
        let empty = state(filters: false)
        #expect(decide("A", .shift, in: empty) == .pass)
        #expect(decide("G", .shift, in: empty) == .pass)
        #expect(decide("d", in: empty) == .pass)
        #expect(decide("1", in: empty) == .run(.overview))
        #expect(decide("2", in: empty) == .run(.reviews))
    }

    @Test func nothingRunsWhileTheConnectSheetIsUp() {
        let keys: [(String, Shortcut.Modifiers)] = [
            ("1", []), ("2", []), ("A", .shift), ("G", .shift), ("d", []), ("r", [])
        ]
        for (characters, modifiers) in keys {
            #expect(
                decide(characters, modifiers, in: state(sheet: true, onReviews: true)) == .pass,
                "key \(characters)"
            )
        }
    }

    @Test func rRepliesOnTheReviewsScreenOnly() {
        #expect(decide("r", in: state(onReviews: true)) == .run(.replyToFirstReview))
        #expect(decide("R", in: state(onReviews: true)) == .run(.replyToFirstReview), "caps lock")
        #expect(decide("r", in: state()) == .pass, "another screen")
        #expect(decide("r", in: state(filters: false, onReviews: true)) == .pass, "nothing connected")
        #expect(decide("R", .shift, in: state(onReviews: true)) == .pass)
        #expect(decide("r", .command, in: state(onReviews: true)) == .pass, "⌘R is Refresh")
        #expect(decide("r", in: state(text: true, onReviews: true)) == .type)
    }

    @Test func commandControlOrOptionHeldIsNoShortcut() {
        for held in [Shortcut.Modifiers.command, .control, .option, [.command, .shift]] {
            #expect(decide("1", held, in: state()) == .pass)
            #expect(decide("d", held, in: state()) == .pass)
            #expect(decide("A", held.union(.shift), in: state()) == .pass)
        }
    }

    @Test func capsLockMakesNoDifference() {
        // Caps lock turns "d" into "D" without shift; it is not a modifier here.
        #expect(decide("D", in: state()) == .run(.cycleRange))
        #expect(decide("a", .shift, in: state()) == .run(.appStoreOnly))
    }

    @Test func typingWins() {
        let typing = state(text: true)
        #expect(decide("1", in: typing) == .type)
        #expect(decide("d", isRepeat: true, in: typing) == .type)
        #expect(decide("A", .shift, in: typing) == .type)
        #expect(decide("x", in: typing) == .pass)
    }

    @Test func aHeldKeyRunsOnce() {
        #expect(decide("d", isRepeat: true, in: state()) == .swallow)
        #expect(decide("1", isRepeat: true, in: state()) == .swallow)
        #expect(decide("x", isRepeat: true, in: state()) == .pass)
    }

    @MainActor
    @Test func performChecksTheSameCondition() async {
        let app = AppModel(scenario: .empty, clock: { reviewsFixedNow })
        await app.reload()
        #expect(!app.filtersEnabled)
        #expect(!Shortcut.cycleRange.perform(on: app))
        #expect(!Shortcut.appStoreOnly.perform(on: app))
        #expect(app.range == .last30Days)
        #expect(app.storeFilter == .all)
        #expect(Shortcut.reviews.perform(on: app))
        #expect(app.route == .reviews)

        app.isConnectSheetPresented = true
        #expect(!Shortcut.overview.perform(on: app))
        #expect(app.route == .reviews)
    }

    @MainActor
    @Test func replyAsksTheReviewsScreenOnlyWhenItShows() async {
        let app = AppModel(scenario: .sample, clock: { reviewsFixedNow })
        await app.reload()
        #expect(!Shortcut.replyToFirstReview.perform(on: app))
        #expect(app.replyRequests == 0)

        app.route = .reviews
        #expect(Shortcut.replyToFirstReview.perform(on: app))
        #expect(app.replyRequests == 1)
    }

    @MainActor
    @Test func replyIsOffOnOwnData() async {
        let own = Demo.repositories(.sample, now: reviewsFixedNow)
        let app = AppModel(ownData: own, clock: { reviewsFixedNow })
        await app.reload()
        app.route = .reviews
        #expect(app.filtersEnabled)
        #expect(!Shortcut.replyToFirstReview.perform(on: app))
        #expect(app.replyRequests == 0)
        #expect(Shortcut.cycleRange.perform(on: app))
    }
}
