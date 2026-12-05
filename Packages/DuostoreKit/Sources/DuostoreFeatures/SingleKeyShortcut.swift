import Foundation

/// The window shortcuts without ⌘: `1`, `2`, `⇧A`, `⇧G`, `D` and `R`. The app's key monitor and its
/// menu items both use this type, so a key and its menu item always agree on what runs and when.
public enum SingleKeyShortcut: CaseIterable, Equatable, Sendable {
    case overview, reviews, appStoreOnly, googlePlayOnly, cycleRange
    /// `R` on All reviews: opens the reply composer on the first review in the list.
    case replyToFirstReview

    /// The modifier keys held with a key, as the app reads them from a key event. Caps lock is not
    /// one of them: it makes no difference.
    public struct Modifiers: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static let shift = Modifiers(rawValue: 1 << 0)
        public static let command = Modifiers(rawValue: 1 << 1)
        public static let control = Modifiers(rawValue: 1 << 2)
        public static let option = Modifiers(rawValue: 1 << 3)
    }

    /// What decides whether a key is typing and whether a shortcut may run.
    public struct State: Equatable, Sendable {
        /// An editable text has focus, the palette is open in this window, or the key is for a
        /// sheet or popover: single keys are typing there.
        public var textHasFocus: Bool
        public var filtersEnabled: Bool
        public var isConnectSheetPresented: Bool
        /// All reviews is the screen showing.
        public var isOnReviews: Bool
        /// Replies can be sent from the data that is showing.
        public var canReply: Bool

        public init(
            textHasFocus: Bool, filtersEnabled: Bool, isConnectSheetPresented: Bool, isOnReviews: Bool = false,
            canReply: Bool = true
        ) {
            self.textHasFocus = textHasFocus
            self.filtersEnabled = filtersEnabled
            self.isConnectSheetPresented = isConnectSheetPresented
            self.isOnReviews = isOnReviews
            self.canReply = canReply
        }
    }

    /// What the key monitor does with a key-down event.
    public enum Decision: Equatable, Sendable {
        /// Not a single-key shortcut, or one that is off right now: the event goes on as usual.
        case pass
        /// Typing: the event goes straight to the focused text, past the menu.
        case type
        /// A held key repeating a shortcut: taken, and nothing runs.
        case swallow
        /// Run the shortcut and take the event.
        case run(SingleKeyShortcut)
    }

    /// The key as the menu shows it.
    public var character: Character {
        switch self {
        case .overview: "1"
        case .reviews: "2"
        case .appStoreOnly: "a"
        case .googlePlayOnly: "g"
        case .cycleRange: "d"
        case .replyToFirstReview: "r"
        }
    }

    public var needsShift: Bool {
        self == .appStoreOnly || self == .googlePlayOnly
    }

    /// The shortcut for a key: its character (either case), shift exactly as listed, no ⌘, ⌃ or ⌥.
    public static func match(characters: String?, modifiers: Modifiers) -> SingleKeyShortcut? {
        guard modifiers.isDisjoint(with: [.command, .control, .option]),
              let characters = characters?.lowercased(), characters.count == 1
        else { return nil }
        let shifted = modifiers.contains(.shift)
        return allCases.first { String($0.character) == characters && $0.needsShift == shifted }
    }

    /// The same condition as the menu item's: nothing while the connect sheet is up, the filter
    /// and range keys only when there is data (the top bar turns its filters off too), and `R` only
    /// on All reviews with data that takes replies.
    public func isEnabled(in state: State) -> Bool {
        guard !state.isConnectSheetPresented else { return false }
        switch self {
        case .overview, .reviews: return true
        case .appStoreOnly, .googlePlayOnly, .cycleRange: return state.filtersEnabled
        case .replyToFirstReview: return state.filtersEnabled && state.isOnReviews && state.canReply
        }
    }

    /// The monitor's whole decision for one key-down event.
    public static func decide(
        characters: String?, modifiers: Modifiers, isRepeat: Bool, state: State
    ) -> Decision {
        guard let shortcut = match(characters: characters, modifiers: modifiers) else { return .pass }
        if state.textHasFocus {
            return .type
        }
        if isRepeat {
            return .swallow
        }
        return shortcut.isEnabled(in: state) ? .run(shortcut) : .pass
    }
}

@MainActor
public extension SingleKeyShortcut.State {
    /// The app's state, with `textHasFocus` from the key monitor.
    init(_ app: AppModel, textHasFocus: Bool = false) {
        self.init(
            textHasFocus: textHasFocus, filtersEnabled: app.filtersEnabled,
            isConnectSheetPresented: app.isConnectSheetPresented, isOnReviews: app.route == .reviews,
            canReply: app.canReply
        )
    }
}

@MainActor
public extension SingleKeyShortcut {
    /// Runs the shortcut when it is enabled; returns whether it ran.
    @discardableResult
    func perform(on app: AppModel) -> Bool {
        guard isEnabled(in: SingleKeyShortcut.State(app)) else { return false }
        switch self {
        case .overview, .reviews:
            app.isPalettePresented = false
            app.route = self == .overview ? .overview : .reviews
        case .appStoreOnly:
            app.applyStoreFilter(.only(.appStore))
        case .googlePlayOnly:
            app.applyStoreFilter(.only(.googlePlay))
        case .cycleRange:
            app.cycleRange()
        case .replyToFirstReview:
            app.requestReplyToFirstReview()
        }
        return true
    }
}
