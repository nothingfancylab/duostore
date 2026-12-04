import CoreGraphics

/// Where a restored window should go. Rects use AppKit screen coordinates (origin bottom-left,
/// y grows upwards); `screens` are the visible frames of every connected display.
public enum WindowGeometry {
    /// The height of the strip at the top of a window that the person drags it by.
    public static let titleStripHeight: CGFloat = 28
    /// How much of the title strip must be on a display for the window to count as reachable.
    public static let reachableWidth: CGFloat = 80

    /// nil when the window can be reached as it is: its title strip has at least
    /// `reachableWidth` points (or its whole width, if narrower) on some display's visible area.
    /// That leaves alone a window across two displays or under the Dock. Otherwise the frame
    /// moved onto the nearest display, shrunk only where it is larger than that display.
    public static func pulledBack(_ frame: CGRect, screens: [CGRect]) -> CGRect? {
        guard !screens.isEmpty, !isReachable(frame, screens: screens) else { return nil }
        let centre = CGPoint(x: frame.midX, y: frame.midY)
        // Non-empty: checked above.
        let target = screens.min { distance(centre, $0) < distance(centre, $1) } ?? screens[0]
        let size = CGSize(width: min(frame.width, target.width), height: min(frame.height, target.height))
        let left = min(max(frame.minX, target.minX), target.maxX - size.width)
        let bottom = min(max(frame.minY, target.minY), target.maxY - size.height)
        return CGRect(x: left, y: bottom, width: size.width, height: size.height)
    }

    /// True when the window's title strip has enough width on one display's visible area.
    public static func isReachable(_ frame: CGRect, screens: [CGRect]) -> Bool {
        let strip = CGRect(
            x: frame.minX,
            y: frame.maxY - titleStripHeight,
            width: frame.width,
            height: titleStripHeight
        )
        let needed = min(reachableWidth, frame.width)
        return screens.contains { screen in
            let overlap = strip.intersection(screen)
            return !overlap.isNull && overlap.width >= needed && overlap.height > 0
        }
    }

    /// Distance from a point to the nearest point of a rect (0 inside it).
    static func distance(_ point: CGPoint, _ rect: CGRect) -> CGFloat {
        let across = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let down = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return (across * across + down * down).squareRoot()
    }
}
