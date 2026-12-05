import Foundation

/// The one currency every amount is shown in, chosen in Settings.
public enum DisplayCurrency {
    public struct Option: Equatable, Sendable, Identifiable {
        public let code: String
        /// "USD — US Dollar".
        public let label: String

        public var id: String {
            code
        }
    }

    /// The euro and every currency the European Central Bank publishes, by code.
    public static let codes: [String] = ([CurrencyRates.base] + CurrencyRates.publishedCodes).sorted()

    public static var options: [Option] {
        let english = Locale(identifier: "en_US")
        return codes.map { code in
            let name = english.localizedString(forCurrencyCode: code) ?? code
            return Option(code: code, label: "\(code) \u{2014} \(name)")
        }
    }

    /// The line under the Settings picker.
    public static func footnote(ratesDate: Date?) -> String {
        guard let ratesDate else {
            return "Converted with the European Central Bank’s latest reference rates, fetched while a store is "
                + "connected. For information only."
        }
        return "Converted with the European Central Bank’s reference rates of \(CurrencyRates.dayText(ratesDate)). "
            + "For information only."
    }

    /// The region's currency when it is in the list, else US dollars.
    public static func defaultCode(for locale: Locale = .current) -> String {
        guard let code = locale.currency?.identifier.uppercased(), codes.contains(code) else { return "USD" }
        return code
    }
}

/// Where the chosen display currency is kept.
public protocol DisplayCurrencyStore: Sendable {
    /// The saved code when it is still in the list, else the default.
    func load() -> String
    func save(_ code: String)
}

/// Keeps the choice in the app's preferences.
public struct UserDefaultsDisplayCurrencyStore: DisplayCurrencyStore {
    static let key = "displayCurrency"
    private let suiteName: String?
    private let locale: Locale

    /// `suiteName` nil is the app's standard preferences; tests pass their own suite.
    public init(suiteName: String? = nil, locale: Locale = .current) {
        self.suiteName = suiteName
        self.locale = locale
    }

    private var defaults: UserDefaults {
        suiteName.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    public func load() -> String {
        guard let saved = defaults.string(forKey: Self.key), DisplayCurrency.codes.contains(saved) else {
            return DisplayCurrency.defaultCode(for: locale)
        }
        return saved
    }

    public func save(_ code: String) {
        guard DisplayCurrency.codes.contains(code) else { return }
        defaults.set(code, forKey: Self.key)
    }
}

/// Keeps the choice in memory: tests and scripted runs.
public final class InMemoryDisplayCurrencyStore: DisplayCurrencyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var code: String?
    private let locale: Locale

    public init(_ code: String? = nil, locale: Locale = .current) {
        self.code = code
        self.locale = locale
    }

    public func load() -> String {
        lock.withLock { code } ?? DisplayCurrency.defaultCode(for: locale)
    }

    public func save(_ code: String) {
        guard DisplayCurrency.codes.contains(code) else { return }
        lock.withLock { self.code = code }
    }
}
