import XCTest

final class WorkspaceTests: AppTestCase {
    private var unfocusedPanes: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "terminal-unfocused")
    }

    func testTabsKeepIndependentSessions() {
        launchPractice(["-ui-test-light"])
        run("cd projects")
        run("echo first-tab")
        expectTerminal("\nfirst-tab")
        tap(element("new-tab"))
        tap(app.buttons["New Practice Shell"])
        expectGone("first-tab")
        expectTerminal("guest@practice:~$")
        terminal.tap()
        run("echo second-tab")
        expectTerminal("\nsecond-tab")
        snapshot("two-tabs")
        tap(app.buttons["tab-0"])
        expectTerminal("first-tab")
        expectNotInTerminal("second-tab")
        // A terminal that moved between tabs keeps its theme background.
        expectBackground(0xFBF4E7)
        tap(app.buttons["tab-1"])
        expectTerminal("second-tab")
        tap(app.buttons["close-tab-1"])
        expectTerminal("first-tab")
        XCTAssertFalse(app.buttons["tab-1"].exists)
    }

    func testAPhoneOnItsSideKeepsRoomForTheTerminal() throws {
        try XCTSkipUnless(isPhone, "an iPad has room for everything")
        launchPractice(["-ui-test-key-row"])
        XCUIDevice.shared.orientation = .landscapeLeft
        // The tabs share the title's row, and the keys share the suggestions' row.
        XCTAssertTrue(element("bar-folder").waitForExistence(timeout: 10))
        let level = expectation(for: NSPredicate { [app] _, _ in
            guard let app else { return false }
            return abs(app.buttons["tab-0"].frame.midY - app.buttons["more"].frame.midY) < 12
                && abs(app.buttons["key-Escape"].frame.midY - app.buttons["bar-assistant"].frame.midY) < 12
        }, evaluatedWith: nil)
        wait(for: [level], timeout: 10)
        terminal.tap()
        run("help")
        expectGone("Type help to see")
        // Measured without the keyboard, which a simulator doesn't always show.
        let screen = app.windows.firstMatch.frame
        let keyboard = app.keyboards.firstMatch
        let covered = keyboard.exists ? max(0, screen.maxY - keyboard.frame.minY) : 0
        XCTAssertLessThan(screen.height - covered - terminal.frame.height, 160, "taken by bars")
        XCTAssertGreaterThanOrEqual(transcript.label.split(separator: "\n").count, 4, transcript.label)
        snapshot("phone-on-its-side")
        tap(element("new-tab"))
        tap(app.buttons["New Practice Shell"])
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        tap(app.buttons["tab-0"])
        expectGone("Type help to see")
    }

    func testSplitPanesRunSideBySide() throws {
        try XCTSkipIf(isPhone, "iPhone shows one pane at a time and has no split buttons")
        launchPractice()
        run("echo left-pane")
        expectTerminal("\nleft-pane")
        split("split-right")
        expectTerminal("guest@practice")
        expectGone("left-pane")
        run("echo right-pane")
        expectTerminal("\nright-pane")
        split("split-down")
        expectTerminal("guest@practice")
        run("colors")
        expectTerminal("colour 36")
        expectCount(2, of: unfocusedPanes)
        snapshot("split-panes")
        primeHardwareKeyboard()
        app.typeKey("]", modifierFlags: .command)
        expectTerminal("left-pane")
        app.typeKey("w", modifierFlags: .command)
        expectGone("left-pane")
        expectCount(1, of: unfocusedPanes)
    }

    func testPaneHeaderEnlargesAndCloses() throws {
        try XCTSkipIf(isPhone, "iPhone shows one pane at a time and has no pane headers")
        launchPractice()
        XCTAssertFalse(element("pane-header-0").exists, "a single pane has no header")
        run("echo left-pane")
        expectTerminal("\nleft-pane")
        split("split-right")
        expectCount(1, of: unfocusedPanes)
        XCTAssertTrue(element("pane-header-1").exists)
        XCTAssertTrue(app.buttons["pane-menu-1"].exists)
        XCTAssertTrue(element("pane-divider").exists)
        tap(app.buttons["pane-enlarge-1"])
        expectCount(0, of: unfocusedPanes)
        XCTAssertFalse(element("pane-divider").exists)
        snapshot("enlarged-pane")
        tap(app.buttons["pane-enlarge-1"])
        expectCount(1, of: unfocusedPanes)
        tap(app.buttons["pane-close-1"])
        expectCount(0, of: unfocusedPanes)
        XCTAssertFalse(element("pane-header-0").exists)
        expectTerminal("left-pane")
        // The keyboard is back with the pane that is left.
        run("echo still-typing")
        expectTerminal("\nstill-typing")
    }

    func testClosingABusySessionAsksAndCanBeReopened() {
        launchPractice()
        run("top")
        expectTerminal("Press q to quit")
        tap(app.buttons["close-tab-0"])
        tap(app.alerts.buttons["Cancel"])
        expectTerminal("Press q to quit")
        tap(app.buttons["close-tab-0"])
        XCTAssertTrue(app.alerts.staticTexts["A program is still running."].waitForExistence(timeout: 10))
        snapshot("close-question")
        tap(app.alerts.buttons["Close"].firstMatch)
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 10))
        tap(app.buttons["more"])
        tap(app.buttons["Reopen Closed Tab"])
        expectTerminal("guest@practice:~$")
        expectNotInTerminal("Press q to quit")
    }

    func testKeyboardShortcutsForTabs() throws {
        try XCTSkipIf(isPhone, "shortcuts need a hardware keyboard")
        launchPractice()
        run("echo one")
        expectTerminal("\none")
        primeHardwareKeyboard()
        app.typeKey("t", modifierFlags: .command)
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        expectTerminal("guest@practice")
        run("echo two")
        expectTerminal("\ntwo")
        primeHardwareKeyboard()
        app.typeKey("1", modifierFlags: .command)
        expectTerminal("\none")
        app.typeKey("2", modifierFlags: .command)
        expectTerminal("\ntwo")
        app.typeKey("k", modifierFlags: .command)
        wait(for: transcript, "NOT (label CONTAINS %@)", "echo two")
    }

    func testNewWindowStartsItsOwnWorkspace() throws {
        try XCTSkipIf(isPhone, "iPhone has one window")
        launchPractice()
        run("echo original-window")
        expectTerminal("\noriginal-window")
        primeHardwareKeyboard()
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
        snapshot("new-window")
    }

    func testTabsComeBackAfterRelaunch() {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launchPractice(environment: state)
        tap(element("new-tab"))
        tap(app.buttons["New Practice Shell"])
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        app.terminate()
        launch(environment: state)
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 30))
        expectTerminal("guest@practice")
    }

    func testExitAndReconnectKeepTheScrollback() {
        launchPractice()
        run("echo before-exit")
        expectTerminal("\nbefore-exit")
        run("exit")
        wait(for: element("connection-title"), "label CONTAINS %@", "shell ended")
        snapshot("disconnected")
        tap(app.buttons["reconnect"])
        expectTerminal("guest@practice:~$")
        expectTerminal("before-exit")
    }
}
