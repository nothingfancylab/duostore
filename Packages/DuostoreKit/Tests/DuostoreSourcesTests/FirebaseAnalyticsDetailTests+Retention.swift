import DuostoreCore
@testable import DuostoreSources
import Foundation
import Testing

private typealias Fixtures = FirebaseAnalyticsFixtures

/// The two retention requests: what a refusal of either leaves, and what a missing day means.
extension FirebaseAnalyticsDetailTests {
    @Test func retentionRefusedByStreamIsKeptForTheProperty() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptWindows(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        refuse(transport, 400)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.cohortReport(byStream: false, [("0000", "50")]))
        let detail = try await detail(transport)
        #expect(detail.retentionState == .loaded)
        // A day nobody came back on has no row.
        #expect(detail.retention.map(\.streamID) == [nil])
        #expect(detail.retention.map { [$0.newUsers, $0.day1, $0.day7] } == [[50, 0, 0]])
        #expect(Fixtures.reportBodies(transport).suffix(2).map { Fixtures.names($0, "dimensions").count } == [3, 2])
        #expect(transport.unscriptedRequests.isEmpty)
    }

    /// What each of the two answers says about withheld groups, and then the users of day 1 and day 7 of the stream
    /// and of the property, when only days 0 and 1 have a row.
    struct Thresholds: Sendable {
        let byStream: Bool?
        let property: Bool?
        let expected: [[Double?]]
    }

    @Test(arguments: [
        Thresholds(byStream: true, property: nil, expected: [[10, nil], [20, 0]]),
        Thresholds(byStream: false, property: true, expected: [[10, 0], [20, nil]]),
        Thresholds(byStream: nil, property: false, expected: [[10, 0], [20, 0]]),
        Thresholds(byStream: true, property: true, expected: [[10, nil], [20, nil]])
    ])
    func aMissingCohortDayIsZeroUnlessItsAnswerWasThresholded(_ thresholds: Thresholds) async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptWindows(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.cohortReport(
            byStream: true, [("0000", "40"), ("0001", "10")], thresholded: thresholds.byStream
        ))
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.cohortReport(
            byStream: false, [("0000", "50"), ("0001", "20")], thresholded: thresholds.property
        ))
        let detail = try await detail(transport)
        #expect(states(detail) == [.loaded, .loaded, .loaded, .loaded])
        #expect(detail.retention.map(\.streamID) == [Fixtures.iosStream, nil])
        #expect(detail.retention.map { [$0.day1, $0.day7] } == thresholds.expected)
    }

    /// Without the first day there is nothing to take a share of.
    @Test func aWithheldFirstDayWithholdsTheOthers() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptWindows(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        for byStream in [true, false] {
            transport.enqueue(path: Fixtures.reportPath, body: Fixtures.cohortReport(
                byStream: byStream, [("0001", "10")], thresholded: true
            ))
        }
        let detail = try await detail(transport)
        #expect(detail.retention.count == 2)
        #expect(detail.retention.allSatisfy { $0.newUsers == 0 && $0.day1 == nil && $0.day7 == nil })
    }

    /// Only a 400 means that a cohort cannot be split by stream.
    @Test func retentionForbiddenByStreamIsNotAllowed() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptWindows(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        refuse(transport, 403)
        let detail = try await detail(transport)
        #expect(states(detail) == [.loaded, .loaded, .loaded, .notAllowed])
        #expect(detail.retention.isEmpty)
        // The property is not asked for after it.
        #expect(Fixtures.reportBodies(transport).filter { $0["cohortSpec"] != nil }.count == 1)
        #expect(transport.unscriptedRequests.isEmpty)
    }

    @Test func retentionRefusedForThePropertyTooIsUnreadable() async throws {
        let transport = ScriptedTransport()
        Fixtures.scriptUsers(transport)
        Fixtures.scriptWindows(transport)
        transport.enqueue(path: Fixtures.reportPath, body: Fixtures.revenueReport())
        Fixtures.scriptEvents(transport)
        refuse(transport, 400)
        refuse(transport, 400)
        let detail = try await detail(transport)
        #expect(states(detail) == [.loaded, .loaded, .loaded, .unreadable])
        #expect(detail.retention.isEmpty)
    }
}
