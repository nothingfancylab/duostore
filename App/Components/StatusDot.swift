import DuostoreCore
import SwiftUI

/// An 8 pt status mark. Its shape comes from `StatusLevel.symbolName` (circle, triangle, square,
/// ring), so status never relies on colour alone. `label` is read by VoiceOver.
struct StatusDot: View {
    private let level: StatusLevel
    private let label: String

    init(level: StatusLevel, label: String) {
        self.level = level
        self.label = label
    }

    var body: some View {
        Image(systemName: level.symbolName)
            .resizable()
            .scaledToFit()
            .fontWeight(level == .inactive ? .bold : .regular)
            .foregroundStyle(Theme.Color.status(level))
            .frame(width: Theme.Size.statusDot, height: Theme.Size.statusDot)
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isImage)
    }
}
