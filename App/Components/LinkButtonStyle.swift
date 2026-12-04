import SwiftUI

/// A text link in the accent colour: "Open all reviews", "Show all 14", the repository link in About.
struct LinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LinkButtonBody(configuration: configuration)
    }
}

private struct LinkButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .font(Theme.Font.bodyEmphasis)
            .foregroundStyle(isHovered ? Theme.Color.accentHover : Theme.Color.accent)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .onHover { isHovered = $0 }
            .focusRing(radius: Theme.Radius.kbd)
    }
}
