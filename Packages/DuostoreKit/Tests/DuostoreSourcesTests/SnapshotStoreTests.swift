import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// The file snapshot store: what it writes reads back the same, and what it cannot trust is removed.
struct SnapshotStoreTests {
    /// A store in a fresh temporary directory, removed by `removeDirectory`.
    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("duostore-snapshots-\(UUID().uuidString)", isDirectory: true)

    private var files: FileSnapshotStore {
        FileSnapshotStore(directory: directory)
    }

    private func removeDirectory() {
        try? FileManager.default.removeItem(at: directory)
    }

    private static let day = Date(timeIntervalSince1970: 1_795_996_800) // 2026-11-30T00:00:00Z
    /// Fractional seconds, as a real sync time has.
    private static let moment = Date(timeIntervalSince1970: 1_796_119_200.123_456)

    /// One of every stored type, every case of the enums that matter, invented values only.
    static func sample() -> StoredSource {
        let app = AppID(rawValue: "6400000201")
        let reply = ReviewReply(text: "Thanks for writing.", date: moment, viaMCP: true, mcpClient: "Sample client")
        let review = Review(
            id: ReviewID(rawValue: "r1"), app: app, store: .appStore, version: "1.0", country: "Germany",
            language: "German", stars: 4, author: "Sample Reviewer", date: day, title: "Nice", body: "Works well.",
            translation: nil, reply: reply, state: .replied
        )
        let summary = AppSummary(
            id: app, name: "App 1", tint: .violet,
            listings: [StoreListing(store: .appStore, version: "1.1", status: .waitingForReview)],
            isPinned: true, unlistedStores: [.googlePlay]
        )
        let entry = SalesEntry(day: day, app: app, country: "US", kind: .purchase, units: Decimal(string: "3")!,
                               proceeds: Decimal(string: "2.03")!, currency: "EUR")
        let analytics = AppAnalytics(
            state: .loaded(through: day),
            entries: [AnalyticsEntry(day: day, event: .pageView, sourceType: "App Store search", counts: 12.5)],
            firstDay: day.addingTimeInterval(-86400), lastDay: day
        )
        let snapshot = SourceSnapshot(
            apps: [summary], previousVersions: [app: "1.0"], reviews: [review], sales: [entry],
            salesState: .loaded, analytics: [app: analytics, AppID(rawValue: "6400000202"): .init(
                state: .waiting(requested: day)
            )]
        )
        let salesRow = ASCSalesRow(productType: "IA1", units: -1, proceedsPerUnit: Decimal(string: "0.69")!, day: day,
                                   countryCode: "TR", currency: "TRY", appleID: "6400000209", sku: "SKU9",
                                   parentID: "SKU1")
        let analyticsRow = ASCAnalyticsRow(day: day, appleID: "6400000201", event: "Page view",
                                           sourceType: "Web referrer", counts: 7)
        let cache = ConnectorCache(salesDays: [day: [salesRow], day.addingTimeInterval(-86400): []],
                                   analyticsFiles: ["6400000201": [day: [analyticsRow]]],
                                   analyticsRequested: ["6400000202": day])
        let rates = StoredRates(rates: CurrencyRates(date: day, rates: ["USD": Decimal(string: "1.0512")!]),
                                fetchedAt: moment)
        let ratings = StoredRatings(
            ratings: StoreRatings(storefronts: ["US", "TR"], apps: [app: AppRating(average: 4.25, count: 12,
                                                                                   storefronts: ["US"])]),
            fetchedAt: moment, apps: [app]
        )
        return StoredSource(kind: .appStoreConnect, lastSync: moment, snapshot: snapshot,
                            sentReplies: [review.id: reply], cache: cache, rates: rates, ratings: ratings)
    }

    @Test func everyStoredTypeReadsBackTheSame() throws {
        defer { removeDirectory() }
        let stored = Self.sample()
        try files.save(stored)
        #expect(files.load(.appStoreConnect) == stored)
        #expect(files.load(.googlePlay) == nil)
    }

    @Test func everyAnalyticsAndSalesStateReadsBackTheSame() throws {
        let states: [AnalyticsState] = [
            .notRequested, .waiting(requested: nil), .waiting(requested: Self.day), .loaded(through: Self.day),
            .stopped, .notAllowed, .unreadable
        ]
        for state in states {
            let data = try JSONEncoder().encode(AppAnalytics(state: state))
            #expect(try JSONDecoder().decode(AppAnalytics.self, from: data).state == state)
        }
        for state in [SalesState.noVendorNumber, .notAllowed, .loaded] {
            #expect(try JSONDecoder().decode(SalesState.self, from: JSONEncoder().encode(state)) == state)
        }
    }

    @Test func theFileIsPrivateAndLeftOutOfBackups() throws {
        defer { removeDirectory() }
        try files.save(Self.sample())
        let url = files.fileURL(.appStoreConnect)
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        #expect((attributes[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let folder = try FileManager.default.attributesOfItem(atPath: directory.path)
        #expect((folder[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // Saved again: the replaced file keeps both.
        try files.save(Self.sample())
        #expect(try url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names == ["source-appStoreConnect.json"])
    }

    @Test func aFileThatCannotBeTrustedIsRemovedAndReadsAsNothing() throws {
        defer { removeDirectory() }
        let url = files.fileURL(.appStoreConnect)
        var newer = Self.sample()
        newer.version = StoredSource.currentVersion + 1
        var otherKind = Self.sample()
        otherKind.kind = .googlePlay
        let bodies: [Data] = try [
            Data("not json".utf8),
            Data("{\"version\":1}".utf8),
            JSONEncoder().encode(newer),
            JSONEncoder().encode(otherKind),
            Data()
        ]
        for body in bodies {
            try files.save(Self.sample())
            try body.write(to: url)
            #expect(files.load(.appStoreConnect) == nil)
            #expect(!FileManager.default.fileExists(atPath: url.path))
        }
    }

    @Test func deleteRemovesOnlyThatSource() throws {
        defer { removeDirectory() }
        var play = Self.sample()
        play.kind = .googlePlay
        try files.save(Self.sample())
        try files.save(play)
        files.delete(.appStoreConnect)
        files.delete(.appStoreConnect)
        #expect(files.load(.appStoreConnect) == nil)
        #expect(files.load(.googlePlay) == play)
    }

    @Test func theMemoryStoreKeepsAndDeletes() throws {
        let memory = InMemorySnapshotStore()
        try memory.save(Self.sample())
        #expect(memory.load(.appStoreConnect) == Self.sample())
        memory.delete(.appStoreConnect)
        #expect(memory.load(.appStoreConnect) == nil)
    }
}
