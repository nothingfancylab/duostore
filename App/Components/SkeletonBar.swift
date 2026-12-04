import SwiftUI

/// A placeholder bar for a value that is still loading: the hover colour, radius 4, gently pulsing
/// unless Reduce Motion is on. Hidden from accessibility; the text next to it explains the wait.
struct SkeletonBar: View {
    private let width: CGFloat?
    private let height: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    init(width: CGFloat? = nil, height: CGFloat = 12) {
        self.width = width
        self.height = height
    }

    var body: some View {
        RoundedRectangle(cornerRadius: Theme.Radius.kbd)
            .fill(Theme.Color.hover)
            .frame(width: width, height: height)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
            .opacity(dimmed ? 0.55 : 1)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                    dimmed = true
                }
            }
            .accessibilityHidden(true)
    }
}
