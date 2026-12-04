import DuostoreDemo
@testable import DuostoreFeatures
import Foundation
import Testing

private let fixedNow = Date(timeIntervalSince1970: 1_796_119_200) // 2026-12-01T10:00Z

/// Times on the MCP screen: "08:12" for today, "Nov 26" before, in the given time zone.
@MainActor
struct MCPTimeTextTests {
    @Test func dayBoundaryFollowsTheTimeZone() async throws {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        await app.reload()
        // `now` is 10:00Z, 13:00 at GMT+3. 23:30Z the day before is 02:30 today at GMT+3;
        // 20:30Z the day before is 23:30 yesterday there.
        let lateYesterdayZ = fixedNow.addingTimeInterval(-(10 * 3600 + 30 * 60))
        let earlierZ = fixedNow.addingTimeInterval(-(13 * 3600 + 30 * 60))
        let plusThree = try MCPModel(app: app, timeZone: #require(TimeZone(secondsFromGMT: 3 * 3600)))
        await plusThree.load()
        #expect(plusThree.activityTime(lateYesterdayZ) == "02:30")
        #expect(plusThree.lastUsedText(lateYesterdayZ) == "Last used today, 02:30")
        #expect(plusThree.activityTime(earlierZ) == "Nov 30")
        let gmt = MCPModel(app: app, timeZone: .gmt)
        await gmt.load()
        #expect(gmt.activityTime(lateYesterdayZ) == "Nov 30")
        #expect(gmt.lastUsedText(lateYesterdayZ) == "Last used Nov 30")
    }

    @Test func timesFollowTheGivenTimeZone() async throws {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        await app.reload()
        let mcp = try MCPModel(app: app, timeZone: #require(TimeZone(secondsFromGMT: 3 * 3600)))
        await mcp.load()
        // 08:12 GMT is 11:12 at GMT+3.
        #expect(mcp.activityTime(fixedNow.addingTimeInterval(-2 * 3600 + 12 * 60)) == "11:12")
    }

    @Test func timeTexts() async {
        let app = AppModel(scenario: .sample, clock: { fixedNow })
        await app.reload()
        let mcp = MCPModel(app: app, timeZone: .gmt)
        await mcp.load()
        let today = fixedNow.addingTimeInterval(-2 * 3600 + 12 * 60)
        let earlier = fixedNow.addingTimeInterval(-5 * 86400)
        #expect(mcp.activityTime(today) == "08:12")
        #expect(mcp.activityTime(earlier) == "Nov 26")
        #expect(mcp.lastUsedText(today) == "Last used today, 08:12")
        #expect(mcp.lastUsedText(earlier) == "Last used Nov 26")
        #expect(mcp.lastUsedText(nil) == "Not used yet")
    }
}
