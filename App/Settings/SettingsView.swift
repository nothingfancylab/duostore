import DuostoreFeatures
import DuostoreSources
import os
import ServiceManagement
import SwiftUI

/// Duostore › Settings… (⌘,): the one currency every amount is shown in. A change reloads the screens
/// at once through the sync's update stream.
struct SettingsView: View {
    let sync: SourceSync

    @State private var code: String?
    @State private var ratesDate: Date?
    @State private var launchAtLogin = LaunchAtLoginState(status: .notRegistered)

    var body: some View {
        Form {
            Section {
                Picker("Display currency", selection: selection) {
                    ForEach(DisplayCurrency.options) { option in
                        Text(option.label).tag(option.code)
                    }
                }
                .disabled(code == nil)
                .accessibilityIdentifier("settings.currency")
            } footer: {
                Text(DisplayCurrency.footnote(ratesDate: ratesDate))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Section {
                Toggle("Launch at login", isOn: launchAtLoginBinding)
                    .accessibilityIdentifier("settings.launchAtLogin")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(launchAtLogin.footer)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if launchAtLogin.showsOpenLoginItems {
                        Button("Open Login Items") { SMAppService.openSystemSettingsLoginItems() }
                            .buttonStyle(.link)
                            .font(.footnote)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { launchAtLogin = LaunchAtLoginState(status: Self.currentLoginStatus()) }
        // Back from System Settings › Login Items, where "Open Login Items" sends the person.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            let status = Self.currentLoginStatus()
            if status != launchAtLogin.status {
                launchAtLogin = LaunchAtLoginState(status: status)
            }
        }
        .task {
            await load()
            // New rates can land while the window is open.
            for await _ in await sync.updates() {
                await load()
            }
        }
    }

    private var selection: Binding<String> {
        Binding(
            get: { code ?? "" },
            set: { newValue in
                code = newValue
                Task { await sync.setDisplayCurrency(newValue) }
            }
        )
    }

    /// Shows the status the system reports, never the requested value: a change the system refuses or
    /// holds for approval leaves the switch where it was.
    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { launchAtLogin.isOn },
            set: { wantsOn in
                var failure: String?
                do {
                    if wantsOn {
                        try SMAppService.mainApp.register()
                    } else {
                        try SMAppService.mainApp.unregister()
                    }
                } catch {
                    failure = error.localizedDescription
                    Self.log.error("launch at login change failed: \(failure ?? "", privacy: .private)")
                }
                launchAtLogin = LaunchAtLoginState(status: Self.currentLoginStatus(), error: failure)
            }
        )
    }

    private static let log = Logger(subsystem: "com.nothingfancylab.duostore", category: "settings")

    private static func currentLoginStatus() -> LaunchAtLoginStatus {
        switch SMAppService.mainApp.status {
        case .enabled: .enabled
        case .requiresApproval: .requiresApproval
        case .notFound: .notFound
        default: .notRegistered
        }
    }

    private func load() async {
        code = await sync.displayCurrency()
        ratesDate = await sync.ratesDate()
    }
}
