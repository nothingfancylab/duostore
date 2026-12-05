import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// The store choices on a card, in the order of the top bar.
let storeFilterOptions: [StoreFilter] = [.all, .only(.appStore), .only(.googlePlay)]

/// A card's own store control: a small `Segmented` bound to the card's override.
/// Picking the top filter's value removes the override.
struct CardStorePicker: View {
    let app: AppModel
    let card: CardID

    var body: some View {
        Segmented(
            "Store for this card only",
            options: storeFilterOptions,
            selection: Binding(
                get: { app.effectiveFilter(for: card) },
                set: { app.setOverride($0, for: card) }
            ),
            size: .small,
            label: \.cardLabel
        )
    }
}

/// The amber "Only App Store · differs from top filter" tag. It looks like `Pill(.warning)`
/// but truncates instead of growing, so it never pushes past a narrow card.
struct OverrideTag: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Font.pill)
            .foregroundStyle(Theme.Color.amberPillText)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal, 8)
            .frame(minHeight: 18)
            .overlay(Capsule().strokeBorder(Theme.Color.amberBorder, lineWidth: 1))
            .help(text)
            .accessibilityLabel(text)
    }
}

/// A card's header row: the section label, the override tag, then the trailing controls.
/// When everything does not fit on one line, the controls move to a second line.
struct CardHeader<Trailing: View>: View {
    let title: String
    let overrideText: String?
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                titleGroup
                Spacer(minLength: 8)
                trailing()
            }
            VStack(alignment: .leading, spacing: 8) {
                titleGroup
                HStack(spacing: 8) {
                    Spacer(minLength: 0)
                    trailing()
                }
            }
        }
        .padding(.horizontal, Theme.Space.cardHorizontal)
        .padding(.top, Theme.Space.cardVertical)
        .padding(.bottom, 8)
    }

    private var titleGroup: some View {
        HStack(spacing: 8) {
            SectionLabel(title)
                .fixedSize()
            if let overrideText {
                OverrideTag(text: overrideText)
            }
        }
    }
}

/// A 1 pt line along the top edge, between rows of a card.
struct RowDivider: ViewModifier {
    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            Rectangle().fill(Theme.Color.border).frame(height: 1)
        }
    }
}

extension View {
    func rowDivider() -> some View {
        modifier(RowDivider())
    }
}

/// Shown inside a card whose data could not be loaded.
struct CardFailure: View {
    let message: String
    /// The card's title, so the spoken announcement says which card failed.
    let card: String
    let retry: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            StatusDot(level: .warning, label: "Warning")
            Text(message)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Try again", action: retry)
                .buttonStyle(.duostore(.secondary))
        }
        .padding(.horizontal, Theme.Space.rowHorizontal)
        .padding(.vertical, Theme.Space.rowVertical)
        .rowDivider()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card)
        .onAppear { AccessibilityNotification.Announcement("\(card): \(message)").post() }
    }
}

/// A muted line inside a card, e.g. "Nothing needs your attention."
struct CardNote: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Font.body)
            .foregroundStyle(Theme.Color.textMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.rowHorizontal)
            .padding(.vertical, Theme.Space.cardVertical)
            .rowDivider()
    }
}

/// "Data source" rows for the cards whose snapshot carries no provenance of its own.
enum OverviewProvenance {
    static let attention = Provenance(rows: [
        ProvenanceRow(label: "Source", text: "App Store Connect version status, Google Play release status"),
        ProvenanceRow(label: "Reviews", text: "Both stores"),
        ProvenanceRow(label: "Sync issues", text: "From the Sources screen")
    ])

    static func pulse(_ filter: StoreFilter, range: DateRangePreset, ads: ProvenanceRow? = nil) -> Provenance {
        Provenance(rows: [
            ProvenanceRow(label: "Source", text: "App Store Connect and Google Play Console reports, RevenueCat"),
            ProvenanceRow(label: "Stores", text: filter.topBarLabel),
            ProvenanceRow(label: "Range", text: range.longLabel),
            ProvenanceRow(label: "Trend", text: "Net revenue per day")
        ] + (ads.map { [$0] } ?? []))
    }

    static let reviews = Provenance(rows: [
        ProvenanceRow(label: "Source", text: "App Store Connect customer reviews, Google Play reviews"),
        ProvenanceRow(
            label: "Note",
            text: "Google Play only returns reviews from the last 7 days. Older ones will come from this Mac’s archive."
        )
    ])
}

extension DateRangePreset {
    /// "Last 7 days", "Last 30 days", "This month".
    var longLabel: String {
        switch self {
        case .last7Days: "Last 7 days"
        case .last30Days: "Last 30 days"
        case .thisMonth: "This month"
        }
    }
}

/// "1 app", "7 apps"; "1 item", "6 items".
func counted(_ count: Int, _ singular: String, _ plural: String) -> String {
    "\(Format.count(Double(count))) \(count == 1 ? singular : plural)"
}
