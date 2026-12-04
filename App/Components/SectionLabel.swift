import SwiftUI

/// An 11 pt bold uppercase label with 0.06em tracking in the muted colour. Read as a heading.
struct SectionLabel: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(Theme.Font.sectionLabel)
            .tracking(Theme.Font.sectionLabelTracking)
            .textCase(.uppercase)
            .foregroundStyle(Theme.Color.textMuted)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
    }
}
