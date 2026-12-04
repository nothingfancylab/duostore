import DuostoreCore
import SwiftUI

/// The round "i" button on a card that shows where its data comes from. A click pins the popover
/// open (another click closes it); hovering opens it after a short delay and leaving closes it again.
struct DataSourceButton: View {
    private let provenance: Provenance

    @State private var pinned = false
    @State private var hoverOpen = false
    @State private var isHovered = false
    @State private var hoverTask: Task<Void, Never>?

    init(_ provenance: Provenance) {
        self.provenance = provenance
    }

    var body: some View {
        Button {
            hoverTask?.cancel()
            if isPresented {
                pinned = false
                hoverOpen = false
            } else {
                pinned = true
            }
        } label: {
            Image(systemName: "info")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(isHovered || isPresented ? Theme.Color.textPrimary : Theme.Color.textMuted)
                .frame(width: Theme.Size.dataSourceButton, height: Theme.Size.dataSourceButton)
                .overlay(Circle().strokeBorder(Theme.Color.border, lineWidth: 1))
                .contentShape(Circle())
                .focusRing(radius: Theme.Size.dataSourceButton / 2)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Data source")
        .onHover(perform: hoverChanged)
        .popover(isPresented: presentation, arrowEdge: .bottom) {
            DataSourcePanel(provenance: provenance)
                .presentationBackground(Theme.Color.hover)
        }
    }

    private var isPresented: Bool {
        pinned || hoverOpen
    }

    private var presentation: Binding<Bool> {
        Binding(
            get: { isPresented },
            set: { open in
                if !open {
                    pinned = false
                    hoverOpen = false
                }
            }
        )
    }

    private func hoverChanged(_ hovering: Bool) {
        isHovered = hovering
        hoverTask?.cancel()
        hoverTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(hovering ? 350 : 200))
            guard !Task.isCancelled else { return }
            hoverOpen = hovering
        }
    }
}

/// The contents of the "Data source" popover: a section label and label/value rows,
/// 300 wide, 12 pt text, 76 pt label column.
struct DataSourcePanel: View {
    let provenance: Provenance

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Data source")
            ForEach(Array(provenance.rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.label)
                        .foregroundStyle(Theme.Color.textMuted)
                        .frame(width: 76, alignment: .leading)
                    Text(row.text)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.Font.sub)
                .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 14)
        .frame(width: Theme.Size.popoverWidth, alignment: .leading)
        .background(Theme.Color.hover)
    }
}
