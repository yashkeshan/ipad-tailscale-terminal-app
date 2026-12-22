import XCTest

final class TerminalTests: AppTestCase {
    func testFindCountsMatches() {
        launchPractice()
        run("echo needle")
        expectTerminal("\nneedle")
        tap(app.buttons["find"])
        fill("find-field", with: "needle")
        wait(for: element("find-summary"), "label ENDSWITH %@", "of 2")
        snapshot("find")
        tap(app.buttons["find-next"])
        tap(app.buttons["find-done"])
        XCTAssertFalse(element("find-field").exists)
    }

    func testScrollbackCanBeSearched() {
        launchPractice()
        run("echo oldest-line")
        run("seq 200")
        expectTerminal("\n200")
        expectNotInTerminal("oldest-line")
        // Finding a line that has scrolled away brings it back into view.
        tap(app.buttons["find"])
        fill("find-field", with: "oldest-line")
        wait(for: element("find-summary"), "label ENDSWITH %@", "of 2")
        snapshot("scrollback")
        tap(app.buttons["find-done"])
    }

    func testRiskyPasteAsksFirst() throws {
        try XCTSkipIf(isPhone, "uses the Command-V shortcut")
        launchPractice(environment: ["TOTOMINAL_TEST_PASTEBOARD": "echo pasted-one\necho pasted-two\n"])
        primeHardwareKeyboard()
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.alerts["Paste this?"].waitForExistence(timeout: 10))
        snapshot("paste-confirmation")
        tap(app.alerts.buttons["Cancel"])
        expectNotInTerminal("pasted-one")
        terminal.tap()
        primeHardwareKeyboard()
        app.typeKey("v", modifierFlags: .command)
        tap(app.alerts.buttons["Paste"])
        expectTerminal("pasted-two")
    }

    func testKeyRowSendsControlAndArrows() {
        launchPractice(["-ui-test-key-row"])
        run("echo from-history")
        expectTerminal("\nfrom-history")
        tap(app.buttons["key-Up arrow"])
        expectTerminal("$ echo from-history")
        tap(app.buttons["key-Control"])
        XCTAssertTrue(app.buttons["key-Control"].isSelected)
        type("c")
        expectTerminal("^C")
        tap(app.buttons["key-|"])
        expectTerminal("$ |")
        snapshot("key-row")
    }
}
