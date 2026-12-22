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
        expectTerminal("guest@practice:~$")
        expectNotInTerminal("first-tab")
        terminal.tap()
        run("echo second-tab")
        expectTerminal("\nsecond-tab")
        snapshot("two-tabs")
        tap(app.buttons["tab-0"])
        expectTerminal("first-tab")
        expectNotInTerminal("second-tab")
        // A terminal that moved between tabs keeps its theme background.
        expectBackground(0xFBF8FF)
        tap(app.buttons["tab-1"])
        expectTerminal("second-tab")
        tap(app.buttons["close-tab-1"])
        expectTerminal("first-tab")
        XCTAssertFalse(app.buttons["tab-1"].exists)
    }

    func testSplitPanesRunSideBySide() throws {
        try XCTSkipIf(isPhone, "iPhone shows one pane at a time and has no split buttons")
        launchPractice()
        run("echo left-pane")
        expectTerminal("\nleft-pane")
        tap(app.buttons["split-right"])
        expectTerminal("guest@practice")
        expectNotInTerminal("left-pane")
        run("echo right-pane")
        expectTerminal("\nright-pane")
        tap(app.buttons["split-down"])
        expectTerminal("guest@practice")
        run("colors")
        expectTerminal("colour 36")
        XCTAssertEqual(unfocusedPanes.count, 2)
        snapshot("split-panes")
        primeHardwareKeyboard()
        app.typeKey("]", modifierFlags: .command)
        expectTerminal("left-pane")
        app.typeKey("w", modifierFlags: .command)
        expectNotInTerminal("left-pane")
        XCTAssertEqual(unfocusedPanes.count, 1)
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
