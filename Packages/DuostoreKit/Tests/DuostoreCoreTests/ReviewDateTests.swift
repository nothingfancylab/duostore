@testable import DuostoreCore
import Foundation
import Testing

struct ReviewDateTests {
    /// 2026-12-01T10:00:00Z, the UI tests' frozen clock.
    private let now = Date(timeIntervalSince1970: 1_796_119_200)

    @Test func sameYearOmitsTheYear() {
        let date = now.addingTimeInterval(-3 * 86400)
        #expect(Format.shortDate(date, now: now, timeZone: .gmt) == "Nov 28")
    }

    @Test func otherYearShowsTheYear() {
        let lastYear = now.addingTimeInterval(-370 * 86400)
        #expect(Format.shortDate(lastYear, now: now, timeZone: .gmt) == "Nov 26, 2025")
    }

    @Test func yearIsTakenInTheGivenZone() throws {
        // 2026-01-01T02:00:00Z is still 2025 in New York.
        let newYear = Date(timeIntervalSince1970: 1_767_232_800)
        let zone = try #require(TimeZone(identifier: "America/New_York"))
        #expect(Format.shortDate(newYear, now: now, timeZone: .gmt) == "Jan 1")
        #expect(Format.shortDate(newYear, now: now, timeZone: zone) == "Dec 31, 2025")
    }

    @Test func replySenderText() {
        #expect(ReviewReply(text: "x", date: now, viaMCP: false).senderText == "Your reply")
        #expect(ReviewReply(text: "x", date: now, viaMCP: true).senderText == "Sent over MCP")
        #expect(ReviewReply(text: "x", date: now, viaMCP: true, mcpClient: "Desktop agent").senderText
            == "Sent over MCP by Desktop agent")
        #expect(ReviewReply(text: "x", date: now, viaMCP: true, mcpClient: "").senderText == "Sent over MCP")
    }

    @Test func playReplyLimitIsDefinedOnce() {
        #expect(Store.googlePlayReplyLimit == 350)
    }
}
