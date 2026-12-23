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

    private func openSettingsByKey() {
        press(",", [.command, .option])
        XCTAssertTrue(app.buttons["settings-done"].waitForExistence(timeout: 10))
    }

    func testShortcutsPanelListsAppAndShellKeys() {
        launchPractice()
        primeHardwareKeyboard()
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
        primeHardwareKeyboard()
        press(.leftArrow)
        type("e")
        primeHardwareKeyboard()
        press(.rightArrow)
        type("-end\n")
        expectTerminal("\nstart-end")
        type("half")
        primeHardwareKeyboard()
        press(".")
        expectTerminal("$ half^C")
        type("more")
        primeHardwareKeyboard()
        press("c", .control)
        expectTerminal("$ more^C")
    }

    /// ⌘⌫ on its own, because XCUITest may press Command and never send ⌫. It skips only
    /// if the key never reached the app; if it did and the line stayed, it fails.
    func testDeleteToStartOfLineKey() throws {
        launchPractice()
        type("thrown-away")
        primeHardwareKeyboard()
        app.typeKey("\u{8}", modifierFlags: .command)
        // 42 is the HID code of ⌫.
        let arrived = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label CONTAINS %@", "down key=42 "), object: keyLog)
        if XCTWaiter.wait(for: [arrived], timeout: 5) != .completed {
            let attachment = XCTAttachment(string: keyLog.label)
            attachment.name = "keys-seen-by-the-app"
            attachment.lifetime = .keepAlways
            add(attachment)
            throw XCTSkip("XCUITest never sent ⌫ to the app. Check ⌘⌫ with a physical keyboard.")
        }
        run("echo kept")
        expectTerminal("\nkept")
    }

    func testScrollingKeys() {
        launchPractice()
        run("echo top-marker")
        run("seq 300")
        expectTerminal("\n300")
        primeHardwareKeyboard()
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
        primeHardwareKeyboard()
        press("d")
        expectTerminal("guest@practice")
        expectCount(1, of: unfocusedPanes)
        run("echo pane-two")
        expectTerminal("\npane-two")
        primeHardwareKeyboard()
        press(.leftArrow, [.command, .option])
        expectTerminal("\npane-one")
        press(.rightArrow, [.command, .option])
        expectTerminal("\npane-two")
        press("[")
        expectTerminal("\npane-one")
        press("d", [.command, .shift])
        expectTerminal("guest@practice")
        expectCount(2, of: unfocusedPanes)
        press("w")
        expectCount(1, of: unfocusedPanes)

        press("t")
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        expectTerminal("guest@practice")
        run("echo second-tab")
        expectTerminal("\nsecond-tab")
        primeHardwareKeyboard()
        press(.tab, .control)
        expectGone("second-tab")
        press(.tab, [.control, .shift])
        expectTerminal("\nsecond-tab")
        press("[", [.command, .shift])
        expectGone("second-tab")
        press("9")
        expectTerminal("\nsecond-tab")
        press("w", [.command, .option])
        XCTAssertTrue(app.buttons["tab-1"].waitForNonExistence(timeout: 10))
    }

    func testClipboardKeys() {
        launchPractice()
        run("echo copy-me")
        expectTerminal("\ncopy-me")
        primeHardwareKeyboard()
        press("a")
        press("c")
        wait(for: app.staticTexts.matching(identifier: "clipboard").firstMatch, "label CONTAINS %@", "copy-me")
    }

    func testFindKeys() {
        launchPractice()
        run("echo needle")
        expectTerminal("\nneedle")
        primeHardwareKeyboard()
        press("f")
        fill("find-field", with: "needle")
        // Not primed: the terminal can't report it from here, and iPadOS leaves ⌘G to apps.
        let summary = element("find-summary")
        wait(for: summary, "label ENDSWITH %@", "of 2")
        let first = summary.label
        press("g")
        wait(for: summary, "label != %@", first)
        press("g", [.command, .shift])
        wait(for: summary, "label == %@", first)
        tap(app.buttons["find-done"])
        // The same keys with the terminal focused.
        terminal.tap()
        primeHardwareKeyboard()
        press("g")
        XCTAssertTrue(element("find-field").waitForExistence(timeout: 10))
    }

    func testAppKeys() {
        launchPractice()
        primeHardwareKeyboard()
        openSettingsByKey()
        tap(app.buttons["settings-done"])
        terminal.tap()
        primeHardwareKeyboard()
        press("n", [.command, .shift])
        tap(app.buttons["setup-manual"])
        XCTAssertTrue(element("host-address").waitForExistence(timeout: 10))
        tap(app.buttons["Cancel"])
        terminal.tap()
        primeHardwareKeyboard()
        press("/", [.command, .option])
        XCTAssertTrue(app.navigationBars["Help"].waitForExistence(timeout: 10))
        tap(app.buttons["help-done"])
        terminal.tap()
        primeHardwareKeyboard()
        press("=")
        press("+")
        openSettingsByKey()
        tap(element("appearance-link"))
        XCTAssertTrue(app.staticTexts["Text size: 16"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        primeHardwareKeyboard()
        press("-")
        press("0")
        openSettingsByKey()
        tap(element("appearance-link"))
        XCTAssertTrue(app.staticTexts["Text size: 14"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        // A hidden sidebar stays in the tree, off screen.
        let row = app.buttons["sidebar-practice"]
        expectHittable(true, row)
        primeHardwareKeyboard()
        press("s", [.command, .control])
        expectHittable(false, row)
        press("s", [.command, .control])
        expectHittable(true, row)
    }

    func testWindowKeys() {
        launchPractice()
        run("echo original-window")
        expectTerminal("\noriginal-window")
        primeHardwareKeyboard()
        press("n")
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
        press("w", [.command, .shift])
        XCTAssertTrue(app.buttons["open-practice"].waitForNonExistence(timeout: 10))
    }

    /// Holding Command shows the app's list; letting go removes it, and a shortcut typed
    /// quickly never shows it. The wait before it shows is cut to 0.2 s here, because a
    /// synthesized Command is let go after half a second.
    func testHoldingCommand() {
        launchPractice(["-ui-test-fast-hold"])
        primeHardwareKeyboard()
        press("t")
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        expectTerminal("guest@practice")
        XCTAssertEqual(keyCount("shown"), 0, "a quick shortcut must not show the list")

        // Command reaches the app only while it has the hardware keyboard, as it does right
        // after ⌘T: don't tap or type in between.
        XCUIElement.perform(withKeyModifiers: .command) {}
        wait(for: keyLog, "label CONTAINS %@", "shown=1 hidden=1")
        XCTAssertFalse(element("held-shortcuts").exists)
        terminal.tap()
        run("echo released")
        expectTerminal("\nreleased")
    }

    /// For looking at the list only: it is held open by a launch argument, so this is no
    /// evidence that any key shows it.
    func testHeldListPicture() {
        launchPractice(["-ui-test-keep-held-list"])
        XCTAssertTrue(element("held-shortcuts").waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "New Tab"))
            .firstMatch.exists)
        snapshot("command-held")
    }
}
