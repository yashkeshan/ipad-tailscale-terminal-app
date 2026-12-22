import XCTest

/// Hardware keyboard shortcuts, on iPad. Only practice shell commands are typed.
final class KeyboardTests: AppTestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(isPhone, "needs a hardware keyboard")
    }

    private func press(_ key: String, _ modifiers: XCUIElement.KeyModifierFlags = .command) {
        app.typeKey(key, modifierFlags: modifiers)
    }

    private func press(_ key: XCUIKeyboardKey, _ modifiers: XCUIElement.KeyModifierFlags = .command) {
        app.typeKey(key, modifierFlags: modifiers)
    }

    private var unfocusedPanes: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "terminal-unfocused")
    }

    func testShortcutsPanelListsAppAndShellKeys() {
        launchPractice()
        press("/")
        XCTAssertTrue(element("shortcuts-list").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "New Tab"))
            .firstMatch.exists)
        snapshot("shortcuts-panel")
        for _ in 0..<6 { element("shortcuts-list").swipeUp() }
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Escape"))
            .firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["shortcuts-done"])
        terminal.tap()
        run("echo panel-closed")
        expectTerminal("\npanel-closed")
    }

    func testLineEditingAndInterruptKeys() {
        launchPractice()
        type("cho start")
        press(.leftArrow)
        type("e")
        press(.rightArrow)
        type("-end\n")
        expectTerminal("\nstart-end")
        type("thrown-away")
        press(.delete)
        run("echo kept")
        expectTerminal("\nkept")
        type("half")
        press(".")
        expectTerminal("$ half^C")
        type("more")
        press("c", .control)
        expectTerminal("$ more^C")
    }

    func testScrollingKeys() {
        launchPractice()
        run("echo top-marker")
        run("seq 300")
        expectTerminal("\n300")
        press(.upArrow, [.command, .shift])
        expectTerminal("top-marker")
        press(.downArrow, [.command, .shift])
        expectTerminal("\n300")
        press(.upArrow)
        wait(for: transcript, "NOT (label CONTAINS %@)", "\n300")
        press(.downArrow)
        expectTerminal("\n300")
    }

    func testPaneAndTabKeys() {
        launchPractice()
        run("echo pane-one")
        expectTerminal("\npane-one")
        press("d")
        expectTerminal("guest@practice")
        XCTAssertEqual(unfocusedPanes.count, 1)
        run("echo pane-two")
        expectTerminal("\npane-two")
        press(.leftArrow, [.command, .option])
        expectTerminal("\npane-one")
        press(.rightArrow, [.command, .option])
        expectTerminal("\npane-two")
        press("[")
        expectTerminal("\npane-one")
        press("d", [.command, .shift])
        expectTerminal("guest@practice")
        XCTAssertEqual(unfocusedPanes.count, 2)
        press("w")
        XCTAssertEqual(unfocusedPanes.count, 1)

        press("t")
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        expectTerminal("guest@practice")
        run("echo second-tab")
        expectTerminal("\nsecond-tab")
        press(.tab, .control)
        expectNotInTerminal("second-tab")
        press(.tab, [.control, .shift])
        expectTerminal("\nsecond-tab")
        press("[", [.command, .shift])
        expectNotInTerminal("second-tab")
        press("9")
        expectTerminal("\nsecond-tab")
        press("w", [.command, .option])
        XCTAssertFalse(app.buttons["tab-1"].waitForExistence(timeout: 3))
    }

    func testClipboardKeys() {
        launchPractice()
        run("echo copy-me")
        expectTerminal("\ncopy-me")
        press("a")
        press("c")
        wait(for: app.staticTexts.matching(identifier: "clipboard").firstMatch, "label CONTAINS %@", "copy-me")
    }

    func testFindKeys() {
        launchPractice()
        run("echo needle")
        expectTerminal("\nneedle")
        press("f")
        fill("find-field", with: "needle")
        wait(for: element("find-summary"), "label ENDSWITH %@", "of 2")
        press("g")
        press("g", [.command, .shift])
        XCTAssertTrue(element("find-field").exists)
    }

    func testAppKeys() {
        launchPractice()
        press(",")
        XCTAssertTrue(app.buttons["settings-done"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        press("n", [.command, .shift])
        XCTAssertTrue(element("host-address").waitForExistence(timeout: 10))
        tap(app.buttons["Cancel"])
        terminal.tap()
        press("?")
        XCTAssertTrue(app.navigationBars["Help"].waitForExistence(timeout: 10))
        tap(app.buttons["Done"])
        terminal.tap()
        press("=")
        press("+")
        press(",")
        XCTAssertTrue(app.staticTexts["Text size: 16"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        press("-")
        press("0")
        press(",")
        XCTAssertTrue(app.staticTexts["Text size: 14"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        XCTAssertTrue(element("host-list").exists)
        press("s", [.command, .control])
        wait(for: element("host-list"), "exists == %@", "0")
        press("s", [.command, .control])
        XCTAssertTrue(element("host-list").waitForExistence(timeout: 10))
    }

    func testWindowKeys() {
        launchPractice()
        run("echo original-window")
        expectTerminal("\noriginal-window")
        press("n")
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
        press("w", [.command, .shift])
        XCTAssertFalse(app.buttons["open-practice"].waitForExistence(timeout: 5))
    }

    /// Records whether iPadOS shows its own list while Command is held. Evidence for the
    /// decision in `ShortcutHold`, so it records rather than requires a result.
    func testHoldingCommand() {
        launchPractice()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        var inApp = false, inSystem = false
        XCUIElement.perform(withKeyModifiers: .command) {
            Thread.sleep(forTimeInterval: 3)
            snapshot("command-held")
            inApp = app.staticTexts["New Tab"].exists || app.buttons["New Tab"].exists
            inSystem = springboard.staticTexts["New Tab"].exists || springboard.buttons["New Tab"].exists
        }
        let note = XCTAttachment(string: "New Tab visible while Command is held: in the app \(inApp), in SpringBoard \(inSystem)")
        note.name = "note-command-hold"
        note.lifetime = .keepAlways
        add(note)
        run("echo released")
        expectTerminal("\nreleased")
    }
}
