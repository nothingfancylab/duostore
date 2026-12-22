import DuostoreCore
import DuostoreFeatures
import SwiftUI

/// Where Apple's analytics reports stand, in place: the state's sentence and, when they are off or stopped,
/// "Turn On Analytics Reports…". The button only asks; the confirmation says what is written to the account,
/// and only its "Create Report Requests" button writes.
struct AnalyticsNotice: View {
    let app: AppModel
    let state: AnalyticsState
    let identifier: String
    var showsButton = true

    @State private var isConfirming = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.sentence(now: app.now))
                .font(Theme.Font.sub)
                .foregroundStyle(Theme.Color.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("\(identifier).text")
            if showsButton, state.canRequest, app.canRequestAnalytics {
                Button(AnalyticsState.buttonTitle) { isConfirming = true }
                    .buttonStyle(.duostore(.secondary))
                    .disabled(app.isRequestingAnalytics)
                    .accessibilityIdentifier("\(identifier).turnOn")
            }
            if showsButton, let error = app.analyticsRequestError {
                InlineProblem(message: error, identifier: "\(identifier).error")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
        .confirmationDialog(AnalyticsState.confirmTitle, isPresented: $isConfirming) {
            Button("Create Report Requests") {
                Task { await app.requestAnalytics() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(AnalyticsState.confirmMessage)
        }
    }
}
