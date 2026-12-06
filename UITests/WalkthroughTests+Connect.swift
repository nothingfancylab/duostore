import AppKit
import CryptoKit
import XCTest

/// The connect form in a scripted run: nothing reaches the network or the Keychain, so every
/// attempt ends in a refusal and nothing is saved. The success path is covered by package tests.
@MainActor
extension WalkthroughTests {
    private static let invalidKey =
        "This is not an App Store Connect private key. Choose the .p8 file you downloaded from App Store Connect."
    private static let offline = "Can't reach App Store Connect. Check this Mac's internet connection."

    func testConnectFormRefusesWithoutSaving() throws {
        addTeardownBlock { NSPasteboard.general.clearContents() }
        // The Paste button checks the pasteboard when it appears: text has to be there by then.
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString("not a key", forType: .string)
        let app = XCUIApplication()
        app.launchArguments = ["-scenario", "empty", "-frozenNow", frozenNow]
        launchOnScreen(app)
        let elements = app.descendants(matching: .any)
        XCTAssertTrue(elements["overview.empty"].waitForExistence(timeout: 10))

        app.typeKey("n", modifierFlags: .command)
        let open = elements["sheet.connect.appStoreConnect"]
        XCTAssertTrue(open.waitForExistence(timeout: 5))
        open.click()
        XCTAssertTrue(elements["sheet.connect.form"].waitForExistence(timeout: 5))
        let submit = elements["connect.submit"]
        let error = elements["connect.error"]
        let status = elements["connect.key.status"]
        XCTAssertEqual(status.value as? String, "Not loaded")

        submit.click()
        expect(error, says: "Enter the Issuer ID.")

        type("00000000-0000-0000-0000-000000000000", into: elements["connect.field.issuerID"], app: app)
        type("DEMOKEY01", into: elements["connect.field.keyID"], app: app)
        type("80000001", into: elements["connect.field.vendorNumber"], app: app)
        submit.click()
        expect(error, says: "Choose the private key file.")

        paste("not a key", app: app)
        expect(status, value: "Loaded")
        submit.click()
        expect(error, says: Self.invalidKey)
        // The key is dropped after every attempt.
        expect(status, value: "Not loaded")

        // A real key, made here and never written anywhere: the refusing transport answers "offline".
        paste(P256.Signing.PrivateKey().pemRepresentation, app: app)
        expect(status, value: "Loaded")
        XCTAssertFalse(app.debugDescription.contains("PRIVATE KEY"), "the key must not be in the accessibility tree")
        // Without contrast, as for the other sheet: the window behind a sheet is dimmed.
        try audit(app, "connect form", includingContrast: false, sheet: "sheet.connect.form")
        submit.click()
        expect(error, says: Self.offline)
        XCTAssertFalse(app.debugDescription.contains("PRIVATE KEY"))

        elements["connect.cancel"].click()
        let gone = expectation(
            for: NSPredicate(format: "exists == false"), evaluatedWith: elements["sheet.connect.form"]
        )
        wait(for: [gone], timeout: 5)

        elements["sidebar.sources"].click()
        XCTAssertTrue(elements["screen.sources"].waitForExistence(timeout: 5))
        let action = elements["sources.row.appStoreConnect.action"]
        XCTAssertTrue(action.waitForExistence(timeout: 5))
        XCTAssertEqual(action.label, "Connect App Store Connect", "still not connected")
        XCTAssertFalse(elements["sources.row.appStoreConnect.disconnect"].exists)
    }

    /// The form scrolls when it is taller than the display, so the field is brought into view first.
    private func type(_ text: String, into field: XCUIElement, app: XCUIApplication) {
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        reveal(field, in: app)
        field.click()
        field.typeText(text)
    }

    /// Puts `text` on the pasteboard and presses the form's Paste button.
    private func paste(_ text: String, app: XCUIApplication) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        let button = app.descendants(matching: .any)["connect.key.paste"]
        XCTAssertTrue(button.waitForExistence(timeout: 5))
        let enabled = expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: button)
        wait(for: [enabled], timeout: 5)
        reveal(button, in: app)
        button.click()
    }

    private func expect(_ element: XCUIElement, says text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 5), "missing: \(text)", file: file, line: line)
        // A combined element may carry its text as the label or as the value.
        let shown = expectation(
            for: NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", text, text), evaluatedWith: element
        )
        wait(for: [shown], timeout: 5)
    }

    private func expect(_ element: XCUIElement, value: String) {
        let shown = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        wait(for: [shown], timeout: 5)
    }
}
