import SwiftUI

/// A keyboard hint such as "⌘K": 11 pt monospaced, muted, 1 pt border, radius 4.
/// Decorative: the control it sits in carries the shortcut and the label.
struct KeyHint: View {
    private let keys: String

    init(_ keys: String) {
        self.keys = keys
    }

    var body: some View {
        Text(keys)
            .font(Theme.Font.monoSmall)
            .foregroundStyle(Theme.Color.textMuted)
            .padding(.horizontal, 5)
            .frame(minHeight: 18)
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.kbd).strokeBorder(Theme.Color.border, lineWidth: 1))
            .accessibilityHidden(true)
    }
}
