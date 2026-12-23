import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

/// Retention days Google withheld, and crash figures of a property without an app.
extension LiveStoreFirebaseReportTests {
    @Test func aWithheldRetentionDayIsNotAvailableAndADayNobodyCameBackOnIsZero() async throws {
        var detail = Self.detail
        detail.retention = [Self.retention("1001", 40, 10, nil), Self.retention("1002", 20, 0, 0),
                            Self.retention(nil, 50, nil, 5)]
        let report = try await report(Self.data(detail))
        #expect(try value(report.figures, "retentionDay1") == Self.absent)
        #expect(try value(report.figures, "retentionDay7") == .value(0.1))
        #expect(try values(report, "retentionDay1") == [.value(0.25), .value(0), Self.absent])
        #expect(try values(report, "retentionDay7") == [Self.absent, .value(0), Self.absent])
        #expect(report.notes == Self.alwaysNotes + [Self.crashNote, Self.smallGroups])

        // Only what the report shows is explained.
        let ember = try await self.report(Self.data(detail), app: Base.ember)
        #expect(try value(ember.figures, "retentionDay7") == .value(0))
        #expect(!ember.notes.contains(Self.smallGroups))
        let kiln = try await self.report(Self.data(detail), app: Base.kiln)
        #expect(try value(kiln.figures, "retentionDay7") == Self.absent)
        #expect(kiln.notes.contains(Self.smallGroups))
    }

    @Test func theSmallGroupsNoteIsThereOnceForUsersAndRetention() async throws {
        var detail = Self.detail
        detail.windows.removeAll { $0.streamID == "1002" }
        detail.retention = [Self.retention("1001", 40, 10, nil), Self.retention(nil, 50, 20, 5)]
        let both = try await report(Self.data(detail))
        #expect(both.notes.filter { $0 == Self.smallGroups }.count == 1)

        // The windows wait for the next sync, but a withheld retention day is still explained.
        let later = try await report(Self.data(detail), on: Base.day(12, 5))
        #expect(later.notes == Self.alwaysNotes + [Self.smallGroups])
    }

    @Test func aRangeWithoutUsersStillHasThoseOfTheOtherDays() async throws {
        var detail = Self.detail
        detail.windows.removeAll { $0.streamID == "1002" }
        detail.windows.append(AnalyticsWindow(range: "thisMonth", lastDay: Base.day(12, 3), streamID: "1002", users: 0,
                                              users7Day: 3, users28Day: 6, crashAffected: 0, crashFree: nil))
        let ember = try await report(Self.data(detail), app: Base.ember)
        #expect(try value(ember.figures, "users") == .value(0))
        #expect(try value(ember.figures, "users7Day") == .value(3))
        #expect(try value(ember.figures, "users28Day") == .value(6))
        #expect(try value(ember.figures, "crashFreeUsers") == Self.absent)
        #expect(!ember.notes.contains(Self.smallGroups))
    }

    @Test func withheldRollingUsersAreNotAvailableAndExplained() async throws {
        var detail = Self.detail
        detail.windows = detail.windows.map { window in
            AnalyticsWindow(range: window.range, lastDay: window.lastDay, streamID: window.streamID,
                            users: window.users, users7Day: window.streamID == "1002" ? nil : window.users7Day,
                            users28Day: window.users28Day, crashAffected: window.crashAffected,
                            crashFree: window.crashFree)
        }
        let ember = try await report(Self.data(detail), app: Base.ember)
        #expect(try value(ember.figures, "users7Day") == Self.absent)
        #expect(try value(ember.figures, "users") == .value(4))
        #expect(ember.notes.contains(Self.smallGroups))
        #expect(try await !report(Self.data(detail), app: Base.kiln).notes.contains(Self.smallGroups))
    }

    @Test func aPropertyWithOnlyWebStreamsHasNoCrashFigures() async throws {
        var data = Self.data(Self.detail)
        data.streams?.removeAll { $0.platform != "web" }
        let web = try await report(data)
        #expect(web.rows.map(\.sourceID) == ["1003"])
        try expect(web.figures, ["crashFreeUsers", "crashAffectedUsers"], Self.absent)
        #expect(try value(web.figures, "users") == .value(7))

        // One app is enough for the property's own.
        data.streams?.append(AnalyticsStream(id: "1002", name: "Ember Android", platform: "Android", appID: nil))
        #expect(try await value(report(data).figures, "crashFreeUsers") == .value(0.875))
    }
}
