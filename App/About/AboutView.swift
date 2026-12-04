import AppKit
import SwiftUI

/// The About window, in place of the standard About panel: icon, name, version, licence, the
/// repository link and the acknowledgements. The link is the only way out of the app, and only on
/// the user's click: the app itself makes no request.
struct AboutView: View {
    static let windowID = "about"
    /// The content size; the window adds the 32 pt title-bar strip above it.
    static let size = CGSize(width: 360, height: 344)
    static let repositoryTitle = "github.com/nothingfancylab/duostore"
    static let repository = URL(string: "https://github.com/nothingfancylab/duostore")

    @Environment(\.openURL) private var openURL

    /// "Version 0.1.0 (1)", from the bundle.
    static var versionLine: String {
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        return "Version \(version) (\(build))"
    }

    /// The icon from the asset catalog. The running app's `applicationIconImage` can still be the
    /// system placeholder right after a build, before the icon cache catches up.
    private static var icon: NSImage {
        NSImage(named: "AppIcon") ?? NSApplication.shared.applicationIconImage
    }

    var body: some View {
        VStack(spacing: 0) {
            Image(nsImage: Self.icon)
                .resizable()
                .interpolation(.high)
                .frame(width: 96, height: 96)
                // The name below says what it is.
                .accessibilityHidden(true)
                .padding(.bottom, 12)

            Text("Duostore")
                .font(Theme.Font.cardTitleLarge)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("about.name")

            // Selectable so the version can be copied into an issue; no accessibility label on
            // purpose (a selectable text with an explicit label crashes the accessibility tree).
            Text(Self.versionLine)
                .font(Theme.Font.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .textSelection(.enabled)
                .padding(.top, 4)
                .accessibilityIdentifier("about.version")

            Text("Apache-2.0 · © 2026 Nothing Fancy Lab")
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .padding(.top, 8)

            Button(Self.repositoryTitle) {
                if let url = Self.repository {
                    openURL(url)
                }
            }
            .buttonStyle(LinkButtonStyle())
            .help("Opens the repository in your browser")
            .accessibilityHint("Opens in your browser")
            .accessibilityIdentifier("about.repository")
            .padding(.top, 12)

            Rectangle()
                .fill(Theme.Color.border)
                .frame(height: 1)
                .padding(.vertical, 20)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 6) {
                SectionLabel("Acknowledgements")
                Text("No third-party code yet")
                    .font(Theme.Font.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .accessibilityIdentifier("about.acknowledgements")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 32)
        .padding(.top, 44)
        .padding(.bottom, 28)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(Theme.Color.window)
        // Content runs under the hidden title bar; the traffic lights sit over the top padding.
        .ignoresSafeArea(.container, edges: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("About Duostore")
        .accessibilityIdentifier("about.window")
    }
}

#if DEBUG
    #Preview {
        AboutView()
            .preferredColorScheme(.dark)
    }
#endif
