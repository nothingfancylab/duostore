import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Popover content for the sidebar's "Edit": a filter field and one checkbox per app; changes are
/// saved straight away. The list scrolls past `maxListHeight`, so with 30 apps the popover still fits
/// inside the minimum window below the button.
struct PinnedAppsEditor: View {
    let model: AppModel

    /// True while a change is being saved; the checkboxes wait so two quick changes cannot
    /// overwrite each other.
    @State private var isSaving = false
    @State private var filter = ""
    /// The fixed sentence for the last failed save; nil after a success.
    @State private var saveError: String?
    @State private var listHeight: CGFloat = 0

    static let maxListHeight: CGFloat = 320

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel("Pinned apps")
            TextField("Filter apps", text: $filter, prompt: Text("Filter apps"))
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Filter apps")
                .accessibilityIdentifier("sidebar.pinEditor.filter")
            list
            if let saveError {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    StatusDot(level: .problem, label: "Problem")
                    Text(saveError)
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sidebar.pinEditor.error")
                .onAppear { AccessibilityNotification.Announcement(saveError).post() }
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(width: 260, alignment: .leading)
        .presentationBackground(Theme.Color.hover)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Pinned apps")
        .accessibilityIdentifier("sidebar.pinEditor")
    }

    private var shownApps: [AppSummary] {
        let folded = filter.searchFolded
        guard !folded.isEmpty else { return model.allApps }
        return model.allApps.filter { $0.name.searchFolded.contains(folded) }
    }

    private var list: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(shownApps) { app in
                    Toggle(isOn: binding(for: app)) {
                        HStack(spacing: 8) {
                            AppBadge(app: app, size: .small)
                            Text(app.name)
                                .font(Theme.Font.body)
                                .foregroundStyle(Theme.Color.textPrimary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        // Without this the gap between the badge and the name ignores clicks; on a
                        // short name the row's centre lands within a few points of it.
                        .contentShape(Rectangle())
                    }
                    .toggleStyle(.checkbox)
                    .disabled(isSaving)
                    .accessibilityLabel(app.name)
                    .accessibilityIdentifier("sidebar.pinEditor.app.\(app.id.rawValue)")
                }
                if shownApps.isEmpty {
                    Text("No app matches.")
                        .font(Theme.Font.sub)
                        .foregroundStyle(Theme.Color.textMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { listHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.automatic)
        .frame(height: min(listHeight, Self.maxListHeight))
        .accessibilityIdentifier("sidebar.pinEditor.list")
    }

    private func binding(for app: AppSummary) -> Binding<Bool> {
        Binding(
            get: { app.isPinned },
            set: { isPinned in
                guard !isSaving else { return }
                let ids = model.allApps
                    .filter { $0.id == app.id ? isPinned : $0.isPinned }
                    .map(\.id)
                isSaving = true
                Task {
                    do {
                        try await model.repositories.apps.setPinned(ids)
                        saveError = nil
                        await model.reload()
                    } catch is CancellationError {
                        // Not a failed save.
                    } catch {
                        // The checkboxes keep showing the previous pins.
                        saveError = FailureText.sentence(for: error, while: .pins)
                    }
                    isSaving = false
                }
            }
        )
    }
}
