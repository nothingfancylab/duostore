import DuostoreCore
import Foundation

/// What the RevenueCat (LiveStore+RevenueCatReport), AdMob (LiveStore+AdMobReport) and Firebase Analytics
/// (LiveStore+FirebaseReport) reports share. RevenueCat's figures are for the whole project; AdMob's are per AdMob
/// app and Firebase Analytics' per data stream, each row matched to a connected app when it can be. A row matched to
/// no app counts in the totals unless an app filter is set. An app or store filter that keeps no row gives figures
/// "not available from" the source, never zero.
extension LiveStore {
    static let waitingForNextSync = "Waiting for the next sync"
    static let unknownLabel = "Unknown"

    /// A report's figures and their daily series.
    struct Figures {
        var figures: [ReportFigure]
        var daily: [ReportSeries]
    }

    /// The store of an AdMob app's or a Firebase stream's platform; nil for any other platform (web).
    static func reportStore(ofPlatform platform: String) -> Store? {
        switch platform.lowercased() {
        case "ios": .appStore
        case "android": .googlePlay
        default: nil
        }
    }

    /// Whether the query's filters keep no row: then the totals are not available, never zero.
    static func keepsNothing(_ query: SourceReportQuery, rowCount: Int) -> Bool {
        rowCount == 0 && (query.app != nil || query.store != nil)
    }

    /// Whether a row of `store` matched to `app` is kept by the query's store and app filters.
    static func keeps(_ query: SourceReportQuery, store: Store?, app: AppID?) -> Bool {
        (query.store.map { $0 == store } ?? true) && (query.app.map { $0 == app } ?? true)
    }

    /// The range's days up to `asOf`. A later day has not been read, which is not the same as a day of zero, so a
    /// daily series leaves it out.
    static func readDays(_ days: [Date], through asOf: Date?) -> [Date] {
        days.filter { day in asOf.map { day <= $0 } ?? false }
    }
}
