@testable import DuostoreFeatures
import Testing

struct LaunchAtLoginStateTests {
    @Test func onOnlyWhenEnabled() {
        #expect(LaunchAtLoginState(status: .enabled).isOn)
        #expect(!LaunchAtLoginState(status: .notRegistered).isOn)
        #expect(!LaunchAtLoginState(status: .requiresApproval).isOn)
        #expect(!LaunchAtLoginState(status: .notFound).isOn)
    }

    @Test func footerSaysWhatToDo() {
        #expect(LaunchAtLoginState(status: .enabled).footer == "Duostore starts in the menu bar when you log in.")
        #expect(
            LaunchAtLoginState(status: .notRegistered).footer
                == "When on, Duostore starts in the menu bar when you log in."
        )
        #expect(!LaunchAtLoginState(status: .enabled).showsOpenLoginItems)

        let approval = LaunchAtLoginState(status: .requiresApproval)
        #expect(approval.footer == "Allow Duostore in System Settings › General › Login Items.")
        #expect(approval.showsOpenLoginItems)

        let missing = LaunchAtLoginState(status: .notFound)
        #expect(missing.footer == "Launch at login is not available for this copy of Duostore.")
        #expect(!missing.showsOpenLoginItems)
    }

    @Test func anErrorReplacesTheFooter() {
        for status in [LaunchAtLoginStatus.enabled, .notRegistered, .requiresApproval, .notFound] {
            let state = LaunchAtLoginState(status: status, error: "x")
            #expect(state.footer == "Launch at login could not be changed: x")
            #expect(!state.showsOpenLoginItems)
        }
    }
}
