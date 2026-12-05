import DuostoreSources
import SwiftUI

/// Duostore › Settings… (⌘,): the one currency every amount is shown in. A change reloads the screens
/// at once through the sync's update stream.
struct SettingsView: View {
    let sync: SourceSync

    @State private var code: String?
    @State private var ratesDate: Date?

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
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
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

    private func load() async {
        code = await sync.displayCurrency()
        ratesDate = await sync.ratesDate()
    }
}
