import DuostoreCore
import SwiftUI

/// "Saved replies": opens a popover listing each saved reply's title and the start of its text.
/// List only: the repository can read saved replies but not add or remove them yet.
struct SavedRepliesButton: View {
    let replies: [SavedReply]
    @State private var isPresented = false

    var body: some View {
        Button("Saved replies") { isPresented.toggle() }
            .buttonStyle(ToolbarButtonStyle())
            .fixedSize()
            .accessibilityIdentifier("reviews.savedReplies")
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                SavedRepliesPopover(replies: replies)
                    .presentationBackground(Theme.Color.hover)
            }
    }
}

struct SavedRepliesPopover: View {
    let replies: [SavedReply]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionLabel("Saved replies")
            if replies.isEmpty {
                Text("No saved replies yet.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
            } else {
                ForEach(replies) { reply in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reply.title)
                            .font(Theme.Font.subEmphasis)
                            .foregroundStyle(Theme.Color.textPrimary)
                        Text(reply.text)
                            .font(Theme.Font.sub)
                            .foregroundStyle(Theme.Color.textMuted)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        // Not selectable: selectable text inside a combined element is next to the
                        // crash rule (an explicit label on selectable text recurses).
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("Insert one from a reply’s “Insert saved reply” menu.")
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: Theme.Size.popoverWidth, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Saved replies")
        .accessibilityIdentifier("reviews.savedReplies.popover")
    }
}
