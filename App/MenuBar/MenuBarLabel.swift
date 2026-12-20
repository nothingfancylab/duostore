import AppKit
import DuostoreFeatures
import SwiftUI

/// The menu bar item: the Duostore glyph, with a small dot while something needs attention. Glyph and dot
/// are one template image, so the menu bar tints them for its appearance.
struct MenuBarLabel: View {
    let menuBar: MenuBarModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(nsImage: Self.image(hasAttention: menuBar.hasAttention))
            .accessibilityLabel("Duostore")
            .accessibilityValue(menuBar.hasAttention ? "Needs attention" : "")
            .onAppear {
                // Lets the panel and an MCP sign-in reopen the main window when it was never shown.
                SignInPresenter.remember(openWindow)
            }
    }

    /// The glyph is the SF Symbol `chart.bar.xaxis` until a monochrome app mark exists.
    private static func image(hasAttention: Bool) -> NSImage {
        let configuration = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        guard let glyph = NSImage(systemSymbolName: "chart.bar.xaxis", accessibilityDescription: "Duostore")?
            .withSymbolConfiguration(configuration) else { return NSImage() }
        guard hasAttention else {
            glyph.isTemplate = true
            return glyph
        }
        let dot: CGFloat = 6
        let gap: CGFloat = 1.5
        let size = NSSize(width: glyph.size.width + dot / 2, height: glyph.size.height)
        let image = NSImage(size: size, flipped: false) { _ in
            glyph.draw(in: NSRect(origin: .zero, size: glyph.size))
            let dotRect = NSRect(x: size.width - dot, y: size.height - dot, width: dot, height: dot)
            // A clear ring keeps the dot apart from the glyph's bars.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dotRect.insetBy(dx: -gap, dy: -gap)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}
