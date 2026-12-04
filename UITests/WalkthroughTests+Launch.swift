import AppKit
import XCTest

/// Launching the app and checking where its window is.
@MainActor
extension WalkthroughTests {
    /// True when the display the window is on can show a window of `size` in full. The CI
    /// runner's display (1024 × 768) is smaller than the app's minimum window (1100 × 752).
    func displayFits(_ size: CGSize, window frame: CGRect) -> Bool {
        guard let screen = display(of: frame) else { return true }
        return screen.frame.width >= size.width && screen.frame.height >= size.height
    }

    /// The display holding most of `frame` (test coordinates), or the main display.
    func display(of frame: CGRect) -> NSScreen? {
        NSScreen.screens.max { overlap(frame, $0) < overlap(frame, $1) } ?? NSScreen.main
    }

    /// `screen`'s frame in test coordinates: top-left origin at the main display's top-left.
    func testFrame(of screen: NSScreen) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        return CGRect(
            x: screen.frame.minX,
            y: top - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height
        )
    }

    private func overlap(_ frame: CGRect, _ screen: NSScreen) -> CGFloat {
        let shared = frame.intersection(testFrame(of: screen))
        return shared.isNull ? 0 : shared.width * shared.height
    }

    /// Launches the app and checks that the main window's top-left corner is on the display, below
    /// the menu bar, so a window left off-screen (by an earlier test or a restored frame) fails here
    /// and says so. The whole window must be on the display only when the display is large enough.
    func launchOnScreen(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        app.launch()
        let window = app.windows["Duostore"]
        XCTAssertTrue(window.waitForExistence(timeout: 10), "main window", file: file, line: line)
        // The app places the window just after it appears: wait until the frame stops changing.
        var frame = window.frame
        for _ in 0 ..< 20 {
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
            let next = window.frame
            if next == frame {
                break
            }
            frame = next
        }
        guard let display = display(of: frame) else { return }
        // The menu bar (and any notch strip) is above the display's visible area.
        let screen = testFrame(of: display)
        let menuBar = screen.minY + display.frame.maxY - display.visibleFrame.maxY
        XCTAssertTrue(
            frame.minX >= screen.minX - 0.5 && frame.minY >= menuBar - 0.5,
            "main window \(frame) starts off the display \(screen) (menu bar \(menuBar) pt)",
            file: file,
            line: line
        )
        if displayFits(frame.size, window: frame) {
            XCTAssertTrue(
                frame.maxX <= screen.maxX + 0.5 && frame.maxY <= screen.maxY + 0.5,
                "main window \(frame) is not inside the display \(screen)",
                file: file,
                line: line
            )
        }
    }
}
