import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// "Connect a source": the first-release sources, grouped as on the Sources screen. A source that
/// can be connected in this version has a "Connect" button that opens its form; the others say
/// "In a later version". While nothing is connected the sheet also offers the sample data.
struct ConnectSheet: View {
    let scenarios: ScenarioController

    @Environment(\.dismiss) private var dismiss
    /// The form that is open, for the source chosen here or handed over by a Sources row.
    @State private var form: ConnectModel?

    private static let kinds = SourceKind.allCases.filter(\.isInFirstRelease)

    private var model: AppModel {
        scenarios.model
    }

    /// The person's own data with a source connected: sample data is not offered then.
    private var hasConnection: Bool {
        model.isShowingOwnData && model.filtersEnabled
    }

    var body: some View {
        Group {
            if let form {
                ConnectForm(model: form, scenarios: scenarios)
            } else {
                list
            }
        }
        .padding(Theme.Space.page)
        .frame(width: 560)
        .background(Theme.Color.sidebar)
        // One container of the sheet's own size, for the list and for the form.
        .accessibilityElement(children: .contain)
        .accessibilityLabel(form?.title ?? "Connect a source")
        .accessibilityIdentifier(form == nil ? "sheet.connect" : "sheet.connect.form")
        .onAppear {
            if let kind = model.connectSheetSource {
                open(kind)
            }
        }
        .onDisappear {
            model.connectSheetSource = nil
            model.connectSheetEdits = false
        }
    }

    private func open(_ kind: SourceKind) {
        guard let descriptor = model.connections?.descriptor(for: kind) else { return }
        form = ConnectModel(app: model, descriptor: descriptor, editing: model.connectSheetEdits)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: Theme.Space.section) {
            Text("Connect a source")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            ForEach(SourceGroup.allCases, id: \.self) { group in
                let kinds = Self.kinds.filter { $0.group == group }
                if !kinds.isEmpty {
                    groupCard(group, kinds: kinds)
                }
            }

            Text(hasConnection
                ? "The other sources arrive in a later version."
                : "The other sources arrive in a later version. Explore with sample data in the meantime.")
                .font(Theme.Font.body)
                .lineSpacing(Theme.Font.bodyLineSpacing)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button("Close") { dismiss() }
                    .buttonStyle(.duostore(.secondary, size: .regular))
                    .keyboardShortcut(.cancelAction)
                if !hasConnection {
                    Button("Explore with sample data") {
                        scenarios.use(.sample)
                        dismiss()
                    }
                    .buttonStyle(.duostore(.primary, size: .regular))
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    private func groupCard(_ group: SourceGroup, kinds: [SourceKind]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(group.title)
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.top, 16)
                .padding(.bottom, 8)
            ForEach(kinds, id: \.self) { kind in
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            Text(kind.displayName)
                                .font(Theme.Font.bodyEmphasis)
                                .foregroundStyle(Theme.Color.textPrimary)
                            if kind.group == .stores {
                                Pill("Start here", style: .accent)
                            }
                        }
                        Text(Self.gets(kind))
                            .font(Theme.Font.sub)
                            .foregroundStyle(Theme.Color.textMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    rowAction(kind)
                }
                .padding(.horizontal, Theme.Space.rowHorizontal)
                .padding(.vertical, Theme.Space.rowVerticalLoose)
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .top) {
                    Rectangle().fill(Theme.Color.border).frame(height: 1)
                }
            }
        }
        .background(Theme.Color.card, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(Theme.Color.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(group.title)
    }

    /// "Connect" for a source that has a form in this version; a note for the others.
    @ViewBuilder private func rowAction(_ kind: SourceKind) -> some View {
        if model.connections?.descriptor(for: kind) != nil {
            Button("Connect") {
                model.connectSheetEdits = false
                open(kind)
            }
            .buttonStyle(.duostore(.secondary))
            .accessibilityLabel("Connect \(kind.displayName)")
            .accessibilityIdentifier("sheet.connect.\(kind.rawValue)")
        } else {
            Text("In a later version")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
        }
    }

    /// What each source brings, as in the empty Overview mock-up.
    private static func gets(_ kind: SourceKind) -> String {
        switch kind {
        case .appStoreConnect: "Finds your iOS and Mac apps. Reviews, sales, version status."
        case .googlePlay: "Reviews of the Android apps you name, and replies to them."
        case .revenueCat: "Subscribers, trials, subscription revenue."
        case .adMob: "Estimated ad earnings and impressions per app."
        case .firebaseAnalytics: "Active users and sessions per app stream, and version adoption."
        case .appleSearchAds, .googleAds, .crashlytics: ""
        }
    }
}
