import DuostoreCore
import Foundation

/// Reads the European Central Bank's daily reference rates file:
/// `<Cube><Cube time='YYYY-MM-DD'><Cube currency='USD' rate='1.0801'/>…</Cube></Cube>`.
enum ECBRatesParser {
    /// Throws `SourceError.badResponse` for a file that does not parse, has no date or no rates, or holds a
    /// rate that is not a positive decimal number.
    static func parse(_ data: Data) throws -> CurrencyRates {
        let reader = CubeReader()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.shouldResolveExternalEntities = false
        parser.delegate = reader
        guard parser.parse(), !reader.isBad, let time = reader.time, let date = day(time), !reader.rates.isEmpty
        else { throw SourceError.badResponse }
        return CurrencyRates(date: date, rates: reader.rates)
    }

    /// "YYYY-MM-DD" to the start of that day in UTC.
    static func day(_ text: String) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isASCII) }) else { return nil }
        let numbers = parts.compactMap { Int($0) }
        guard numbers.count == 3 else { return nil }
        let components = DateComponents(year: numbers[0], month: numbers[1], day: numbers[2])
        guard let date = UTCDays.calendar.date(from: components),
              UTCDays.calendar.dateComponents([.year, .month, .day], from: date) == components
        else { return nil }
        return date
    }

    /// Digits with at most one decimal point, above zero. `Decimal(string:)` alone would accept "1.08x".
    static func rate(_ text: String) -> Decimal? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }),
              text.count(where: { $0 == "." }) <= 1,
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")), value > 0
        else { return nil }
        return value
    }

    /// Three ASCII capital letters.
    static func isCode(_ text: String) -> Bool {
        text.count == 3 && text.allSatisfy { $0.isASCII && $0.isUppercase }
    }
}

/// Collects the attributes of every `Cube` element; the namespace prefixes do not matter.
private final class CubeReader: NSObject, XMLParserDelegate {
    var time: String?
    var rates: [String: Decimal] = [:]
    var isBad = false

    func parser(
        _: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?,
        attributes: [String: String] = [:]
    ) {
        guard name == "Cube" else { return }
        if let value = attributes["time"] {
            // One day per file: a second date is not the format this reads.
            if time != nil {
                isBad = true
            }
            time = value
        }
        guard let currency = attributes["currency"] else { return }
        guard ECBRatesParser.isCode(currency), let rate = attributes["rate"].flatMap(ECBRatesParser.rate) else {
            isBad = true
            return
        }
        rates[currency] = rate
    }
}
