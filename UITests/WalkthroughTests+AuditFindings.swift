import XCTest

/// Contrast findings `testAccessibilityAudit` does not count, each for a reason shown on a real run.
extension WalkthroughTests {
    /// Whether `issue` on `screen` is not counted (printed with the reason when it is not).
    ///
    /// - A contrast finding on an element that runs past the window's bottom edge (content below the
    ///   fold of the scroll view) is measured on pixels the window does not draw there.
    /// - One measuring artefact, matched by its exact text so it returns if the copy changes: this
    ///   two-line muted detail on the overview fails, while the same colours (6.9:1) at the same size
    ///   pass in the two-line detail three rows below, and this element passes when its text fits on
    ///   one line.
    ///
    /// `ContrastTests` checks the colour pairs themselves.
    @MainActor
    static func isUncounted(_ issue: XCUIAccessibilityAuditIssue, screen: String, window: CGRect) -> Bool {
        guard issue.auditType == .contrast else { return false }
        let reason: String
        if let element = issue.element, element.frame.maxY > window.maxY + 0.5 {
            reason = "below the window's bottom edge, frame \(element.frame)"
        } else if screen == "overview.normal", issue.detailedDescription.contains(overviewArtefact) {
            reason = "known artefact"
        } else {
            return false
        }
        print("Not counted (\(reason)): \(issue.detailedDescription)")
        return true
    }

    private static let overviewArtefact = "App Store · read the message from App Review"
}
