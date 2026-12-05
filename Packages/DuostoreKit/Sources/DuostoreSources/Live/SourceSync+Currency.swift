import DuostoreCore
import Foundation

/// The display currency and the exchange rates the store converts with. Rates are asked for only while a
/// store is connected; a failed fetch is not a source failure and keeps the last good rates.
public extension SourceSync {
    /// The code every amount is shown in.
    func displayCurrency() async -> String {
        await store.displayCurrency
    }

    /// The day of the rates in use; nil until a fetch succeeded.
    func ratesDate() async -> Date? {
        await store.rates?.date
    }

    /// Saves the choice and shows every amount in `code` at once. A code outside the list is ignored.
    func setDisplayCurrency(_ code: String) async {
        guard DisplayCurrency.codes.contains(code) else { return }
        displayCurrencies.save(code)
        await store.setDisplayCurrency(code)
        emit()
    }
}

extension SourceSync {
    func refreshRates() async {
        guard let exchangeRates, !connections.isEmpty, let rates = await exchangeRates.current(),
              await store.rates != rates else { return }
        await store.setRates(rates)
        emit()
        // Kept with every source that has data, so a relaunch within 12 hours does not fetch them again.
        for kind in SourceKind.allCases where connections[kind] != nil {
            await persist(kind)
        }
    }
}
