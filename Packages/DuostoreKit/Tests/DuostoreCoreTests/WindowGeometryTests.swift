import CoreGraphics
import DuostoreCore
import Testing

/// AppKit coordinates: a 1470 × 956 display with a 31 pt menu bar and a 70 pt Dock at the bottom,
/// and a second 1920 × 1080 display to its right.
struct WindowGeometryTests {
    private let main = CGRect(x: 0, y: 70, width: 1470, height: 855)
    private let right = CGRect(x: 1470, y: 0, width: 1920, height: 1055)

    @Test func onScreenIsLeftAlone() {
        let frame = CGRect(x: 100, y: 100, width: 1100, height: 752)
        #expect(WindowGeometry.pulledBack(frame, screens: [main]) == nil)
    }

    @Test func straddlingTwoDisplaysIsLeftAlone() {
        let frame = CGRect(x: 1000, y: 120, width: 1100, height: 752)
        #expect(WindowGeometry.pulledBack(frame, screens: [main, right]) == nil)
    }

    @Test func halfOffTheEdgeIsLeftAlone() {
        let frame = CGRect(x: 900, y: 120, width: 1100, height: 752)
        #expect(WindowGeometry.pulledBack(frame, screens: [main]) == nil)
    }

    @Test func overlappingTheDockIsLeftAlone() {
        let frame = CGRect(x: 100, y: 20, width: 1100, height: 752)
        #expect(WindowGeometry.pulledBack(frame, screens: [main]) == nil)
    }

    @Test func fullyOffScreenIsMovedOnto() throws {
        let frame = CGRect(x: -3000, y: 120, width: 1100, height: 752)
        let moved = try #require(WindowGeometry.pulledBack(frame, screens: [main]))
        #expect(moved == CGRect(x: 0, y: 120, width: 1100, height: 752))
        #expect(WindowGeometry.isReachable(moved, screens: [main]))
    }

    @Test func titleStripAboveTheMenuBarIsMovedDown() throws {
        // The top 28 pt sit above the visible area (in the menu bar or past the display's top).
        let frame = CGRect(x: 100, y: 300, width: 1100, height: 752)
        let moved = try #require(WindowGeometry.pulledBack(frame, screens: [main]))
        #expect(moved.maxY <= main.maxY)
        #expect(moved.minX == 100)
        #expect(moved.size == frame.size)
    }

    @Test func frameFromAnUnpluggedDisplayMovesToTheRemainingOne() throws {
        // Saved on the right display, which is gone.
        let frame = CGRect(x: 2000, y: 100, width: 1440, height: 900)
        let moved = try #require(WindowGeometry.pulledBack(frame, screens: [main]))
        #expect(main.contains(moved))
        // Shrunk only in height, which the remaining display cannot fit.
        #expect(moved.width == 1440)
        #expect(moved.height == main.height)
    }

    @Test func narrowStripCountsWhenTheWholeWidthIsOnScreen() {
        let frame = CGRect(x: 10, y: 100, width: 60, height: 60)
        #expect(WindowGeometry.isReachable(frame, screens: [main]))
    }

    @Test func noScreensChangesNothing() {
        #expect(WindowGeometry.pulledBack(CGRect(x: 0, y: 0, width: 10, height: 10), screens: []) == nil)
    }
}
