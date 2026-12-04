import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The inline reply editor over a `ReplyDraft`: the text, "Insert saved reply", the store's note,
/// the counter (Google Play), "Cancel" and "Send ⌘↵". Used on Overview and on Reviews.
struct ReplyComposer: View {
    @Bindable var draft: ReplyDraft
    let onCancel: () -> Void
    let onSent: (Review) -> Void

    @FocusState private var isTextFocused: Bool

    init(draft: ReplyDraft, onCancel: @escaping () -> Void, onSent: @escaping (Review) -> Void) {
        self.draft = draft
        self.onCancel = onCancel
        self.onSent = onSent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Reply to \(draft.review.author)")
                .font(Theme.Font.sectionLabel)
                .tracking(Theme.Font.sectionLabelTracking)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Color.textMuted)
                .accessibilityHidden(true)

            TextField("", text: $draft.text, axis: .vertical)
                .textFieldStyle(.plain)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(3 ... 10)
                .focused($isTextFocused)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Theme.Color.window, in: RoundedRectangle(cornerRadius: Theme.Radius.small))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.small)
                        .strokeBorder(Theme.Color.border, lineWidth: 1)
                )
                .focusRing(radius: Theme.Radius.small, isFocused: isTextFocused)
                .disabled(draft.isSending)
                .accessibilityLabel("Reply to \(draft.review.author)")
                .accessibilityIdentifier("reply.text")

            Text(draft.note)
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            if let failure = draft.savedRepliesFailure {
                Text(failure)
                    .font(Theme.Font.sub)
                    .foregroundStyle(Theme.Color.textMuted)
                    .accessibilityIdentifier("reply.savedRepliesFailure")
            }

            if let error = draft.error {
                HStack(spacing: 6) {
                    StatusDot(level: .problem, label: "Error")
                    Text(error)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.redPillText)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("reply.error")
            }

            actions
        }
        .padding(12)
        .background(Theme.Color.sidebar, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.control).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Reply")
        .accessibilityIdentifier("reply.composer")
        .task { await draft.loadSavedReplies() }
        .task { await focusText() }
        .onChange(of: draft.error) { _, error in
            if let error {
                AccessibilityNotification.Announcement(error).post()
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(draft.savedReplies) { saved in
                    Button(saved.title) { draft.insert(saved) }
                }
            } label: {
                Text("Insert saved reply")
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.duostore(.secondary))
            .fixedSize()
            .disabled(draft.savedReplies.isEmpty || draft.isSending)
            .accessibilityHint(draft.savedRepliesFailure ?? "")
            .accessibilityIdentifier("reply.insertSaved")

            Button("Cancel", action: onCancel)
                .buttonStyle(.duostore(.plain))
                .disabled(draft.isSending)
                .accessibilityIdentifier("reply.cancel")

            Spacer(minLength: 8)

            if let counter = draft.counter {
                Text(draft.isOverLimit ? "\(counter) · over the limit" : counter)
                    .font(Theme.Font.sub)
                    .monospacedDigit()
                    .foregroundStyle(draft.isOverLimit ? Theme.Color.red : Theme.Color.textMuted)
                    .accessibilityLabel(counterLabel)
                    .accessibilityIdentifier("reply.counter")
            }

            Button {
                send()
            } label: {
                HStack(spacing: 6) {
                    if draft.isSending {
                        ProgressView().controlSize(.mini)
                    }
                    Text("Send")
                    Text("⌘↵")
                        .fontWeight(.medium)
                        .opacity(0.7)
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.duostore(.primary))
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!draft.canSend)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("reply.send")
        }
    }

    private var counterLabel: String {
        let count = draft.counter ?? ""
        return draft.isOverLimit ? "\(count) characters, over the limit" : "\(count) characters"
    }

    /// Moves keyboard focus into the field once it is in the window. Another control (the top bar's
    /// store filter keeps focus from launch) can take it back in the same turn, so try again briefly.
    private func focusText() async {
        for _ in 0 ..< 5 {
            await Task.yield()
            isTextFocused = true
            try? await Task.sleep(for: .milliseconds(50))
            if isTextFocused || Task.isCancelled {
                return
            }
        }
    }

    private func send() {
        Task {
            if let sent = await draft.send() {
                onSent(sent)
            }
        }
    }
}
