import SwiftUI

/// A card surface: the card colour, 1 pt border, radius 10. Padded 16×20 unless `padded` is false
/// (for cards whose rows run edge to edge with their own padding).
struct Card<Content: View>: View {
    private let padded: Bool
    private let content: Content

    init(padded: Bool = true, @ViewBuilder content: () -> Content) {
        self.padded = padded
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content
        }
        .padding(padded ? Theme.Space.cardInsets : EdgeInsets())
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
    }
}
