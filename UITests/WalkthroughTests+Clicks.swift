import AppKit
import ApplicationServices
import XCTest

/// Helpers for clicking rows in a popover: wait until it has settled, centre the row in its list,
/// and on a failed click describe what the test saw.
@MainActor
extension WalkthroughTests {
    /// Waits (at most `timeout`) until every element's frame is unchanged across two reads `gap`
    /// apart and `target` is hittable; returns as soon as that holds, false if it never did.
    @discardableResult
    func waitUntilSettled(
        _ target: XCUIElement, with others: [XCUIElement], gap: TimeInterval = 0.2, timeout: TimeInterval = 5
    ) -> Bool {
        let all = [target] + others
        let deadline = Date().addingTimeInterval(timeout)
        var frames = all.map(\.frame)
        while Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(gap))
            let next = all.map(\.frame)
            if next == frames, target.isHittable {
                return true
            }
            frames = next
        }
        return false
    }

    /// Scrolls `list` towards `row`, in either direction, until the row sits in the list's middle
    /// half or stops moving (the list's end).
    func centre(_ row: XCUIElement, in list: XCUIElement) {
        for _ in 0 ..< 20 {
            let offset = row.frame.midY - list.frame.midY
            if abs(offset) < list.frame.height / 4 {
                return
            }
            let before = row.frame
            let step = min(abs(offset), 120)
            list.scroll(byDeltaX: 0, deltaY: offset > 0 ? -step : step)
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
            if row.frame == before {
                return
            }
        }
    }

    /// The facts behind a click that did nothing, for an assertion message; also attaches a
    /// screenshot of the whole screen.
    func clickReport(
        _ row: XCUIElement, clickedAt point: CGPoint, popover: XCUIElement, window: XCUIElement
    ) -> String {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "click on \(row.identifier) did nothing"
        shot.lifetime = .keepAlways
        add(shot)
        let screen = display(of: window.frame)
        let lines = [
            "window \(window.frame)",
            "display \(screen.map { testFrame(of: $0) }.map { "\($0)" } ?? "?") "
                + "visible \(screen.map { "\($0.visibleFrame)" } ?? "?") (AppKit coordinates)",
            "popover exists \(popover.exists) frame \(popover.exists ? "\(popover.frame)" : "-")",
            "row exists \(row.exists) frame \(row.exists ? "\(row.frame)" : "-")",
            "row hittable \(row.exists && row.isHittable) enabled \(row.exists && row.isEnabled) "
                + "value \(row.exists ? "\(row.value ?? "nil")" : "-")",
            "clicked at \(point); element there: \(elementDescription(at: point))"
        ]
        return lines.joined(separator: "\n")
    }

    /// Role, identifier and owning process of the accessibility element at `point` (top-left
    /// screen coordinates, as XCUITest frames use).
    private func elementDescription(at point: CGPoint) -> String {
        var found: AXUIElement?
        let status = AXUIElementCopyElementAtPosition(
            AXUIElementCreateSystemWide(), Float(point.x), Float(point.y), &found
        )
        guard status == .success, let element = found else { return "none (AX error \(status.rawValue))" }
        func string(_ name: String) -> String {
            var value: AnyObject?
            AXUIElementCopyAttributeValue(element, name as CFString, &value)
            return value as? String ?? ""
        }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let owner = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
        return "\(string(kAXRoleAttribute)) id=\(string("AXIdentifier")) "
            + "label=\(string(kAXDescriptionAttribute)) in \(owner)"
    }
}
