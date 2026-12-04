#if DEBUG
    import DuostoreCore
    import SwiftUI

    /// Every shared component in every state, on the window background. Debug builds only;
    /// open it with the launch argument `-gallery YES`.
    struct ComponentGallery: View {
        @State private var platform: StoreFilter = .all
        @State private var range: DateRangePreset = .last30Days
        @State private var cardStore: StoreFilter = .only(.appStore)

        private let storeOptions: [StoreFilter] = [.all, .only(.appStore), .only(.googlePlay)]

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.section) {
                    Text("Component gallery").font(Theme.Font.pageTitle).foregroundStyle(Theme.Color.textPrimary)
                    kpiSection
                    controlsSection
                    pillsSection
                    statusSection
                    buttonsSection
                    miscSection
                }
                .padding(Theme.Space.page)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Theme.Color.window)
            .bodyText()
        }

        private var kpiSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("KPI tiles")
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220), spacing: Theme.Space.cardGap, alignment: .top)],
                    spacing: Theme.Space.cardGap
                ) {
                    KPITile(GallerySamples.revenue)
                    KPITile(GallerySamples.subscribers, overridePill: "Only App Store") {
                        Segmented(
                            "Store for this card only",
                            options: storeOptions,
                            selection: $cardStore,
                            size: .small
                        ) {
                            $0.cardLabel
                        }
                    }
                    KPITile(GallerySamples.downloads)
                    KPITile(GallerySamples.rating)
                    KPITile(GallerySamples.notConnected)
                    KPITile(GallerySamples.waiting)
                }
            }
        }

        private var controlsSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Segmented")
                HStack(spacing: 16) {
                    Segmented(
                        "Store filter for every card on this screen",
                        options: storeOptions,
                        selection: $platform
                    ) {
                        $0.topBarLabel
                    }
                    Segmented(
                        "Time range for every card on this screen",
                        options: DateRangePreset.allCases,
                        selection: $range
                    ) { $0.label }
                    Segmented("Store for this card only", options: storeOptions, selection: $cardStore, size: .small) {
                        $0.cardLabel
                    }
                }
            }
        }

        private var pillsSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Pills")
                HStack(spacing: 8) {
                    Pill("Live · 2.4", level: .ok)
                    Pill("Waiting for review", level: .warning)
                    Pill("Rejected", level: .problem)
                    Pill("Draft", level: .inactive)
                    Pill("Sample data", style: .warning)
                    Pill("Read only", style: .ok)
                    Pill("Sends to the store", style: .warning)
                    Pill("On", style: .accent)
                    Pill("12", style: .count)
                }
            }
        }

        private var statusSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Status dots and app badges")
                HStack(spacing: 16) {
                    ForEach(GallerySamples.levels, id: \.label) { item in
                        HStack(spacing: 6) {
                            StatusDot(level: item.level, label: item.label)
                            Text(item.label).foregroundStyle(Theme.Color.textSecondary)
                        }
                    }
                }
                HStack(spacing: 10) {
                    ForEach(GallerySamples.apps) { app in
                        AppBadge(app: app, size: .large)
                    }
                    ForEach(GallerySamples.apps) { app in
                        AppBadge(app: app)
                    }
                    ForEach(GallerySamples.apps) { app in
                        AppBadge(app: app, size: .small)
                    }
                }
            }
        }

        private var buttonsSection: some View {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel("Buttons")
                ForEach(DuostoreButtonStyle.Size.allCases, id: \.self) { size in
                    HStack(spacing: 8) {
                        Button("Send") {}.buttonStyle(.duostore(.primary, size: size))
                        Button("Reply") {}.buttonStyle(.duostore(.secondary, size: size))
                        Button("Turn off") {}.buttonStyle(.duostore(.outline, size: size))
                        Button("Cancel") {}.buttonStyle(.duostore(.plain, size: size))
                        Button("Revoke") {}.buttonStyle(.duostore(.destructive, size: size))
                        Button("Send") {}.buttonStyle(.duostore(.primary, size: size)).disabled(true)
                        Button("Reply") {}.buttonStyle(.duostore(.secondary, size: size)).disabled(true)
                    }
                }
            }
        }

        private var miscSection: some View {
            HStack(alignment: .top, spacing: Theme.Space.cardGap) {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Card")
                        Text("A card holds a section of a screen.")
                        HStack(spacing: 6) {
                            Text("Open the palette").foregroundStyle(Theme.Color.textMuted)
                            KeyHint("⌘K")
                            KeyHint("⌘R")
                        }
                        SkeletonBar(width: 160)
                        SkeletonBar(height: 8)
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel("Sparklines")
                        Sparkline(GallerySamples.series([3, 4, 4, 6, 5, 7, 8, 9]), tint: Theme.Color.green)
                        Sparkline(GallerySamples.series([9, 8, 8, 7, 7, 6, 5, 5]), tint: Theme.Color.red)
                        Sparkline(GallerySamples.series([5, 5, 5, 5]), tint: Theme.Color.textMuted)
                        Sparkline(GallerySamples.series([4]), tint: Theme.Color.accent)
                        Sparkline([], tint: Theme.Color.accent)
                    }
                    .frame(width: 120)
                }
                Card(padded: false) {
                    DataSourcePanel(provenance: GallerySamples.provenance)
                        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.control)
                                .strokeBorder(Theme.Color.borderStrong, lineWidth: 1)
                        )
                        .padding(Theme.Space.cardInsets)
                }
            }
        }
    }

    private struct LevelSample {
        let level: StatusLevel
        let label: String
    }

    private enum GallerySamples {
        static let levels = [
            LevelSample(level: .ok, label: "Live"),
            LevelSample(level: .warning, label: "Waiting for review"),
            LevelSample(level: .problem, label: "Rejected"),
            LevelSample(level: .inactive, label: "Not connected")
        ]

        static let apps: [AppSummary] = zip(
            ["Plumeroot", "Nimblefig", "Kiln Timer", "Oddfern", "Mapwren", "Quillbird", "Marrow Fit"],
            AppTint.allCases
        ).map { name, tint in
            AppSummary(id: AppID(rawValue: name), name: name, tint: tint, listings: [], isPinned: false)
        }

        static let provenance = Provenance(rows: [
            ProvenanceRow(label: "Source", text: "App Store Connect sales reports, RevenueCat"),
            ProvenanceRow(label: "Range", text: "Last 30 days"),
            ProvenanceRow(label: "Time zone", text: "App Store: Pacific Time"),
            ProvenanceRow(label: "Last sync", text: "2 min ago")
        ])

        static func series(_ values: [Double]) -> [DayValue] {
            let start = Date(timeIntervalSince1970: 1_764_000_000)
            return values.enumerated().map { index, value in
                DayValue(day: start.addingTimeInterval(Double(index) * 86400), value: value)
            }
        }

        private static func kpi(
            _ title: String,
            _ value: Availability<String>,
            _ delta: Delta?,
            _ sub: String,
            _ spark: [Double]
        ) -> KPI {
            KPI(title: title, value: value, delta: delta, sub: sub, spark: series(spark), provenance: provenance)
        }

        static let revenue = kpi(
            "Net revenue", .value("$7,868"), Delta(current: 118.4, previous: 100),
            "After store fees · Ad spend $2,111", [8, 9, 9, 11, 10, 12, 13, 15]
        )
        static let subscribers = kpi(
            "Active subscribers", .value("1,127"), Delta(current: 0, previous: 0),
            "Trial to paid 38%", [10, 10, 11, 11, 12, 12, 13, 14]
        )
        static let downloads = kpi(
            "Downloads", .value("42,350"), Delta(current: 96.9, previous: 100),
            "First-time installs, all platforms", [14, 13, 14, 12, 12, 11, 12, 11]
        )
        static let rating = kpi(
            "Average rating", .value("4.33 ★"), Delta(current: 100, previous: 100),
            "Mean of the 7 apps shown", [12]
        )
        static let notConnected = kpi(
            "Ad revenue", .notConnected(.adMob), nil, "Connect AdMob in Sources", []
        )
        static let waiting = kpi(
            "Active users", .waiting("First sync in progress, about 2 minutes left"), nil,
            "Firebase Analytics", []
        )
    }

    #Preview("Component gallery") {
        ComponentGallery()
            .frame(width: 1100, height: 900)
            .preferredColorScheme(.dark)
    }
#endif
