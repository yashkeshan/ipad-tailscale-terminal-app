import XCTest

/// What is still there after the app is closed and opened again. All names are made up.
final class PersistenceTests: AppTestCase {
    private func shows(_ identifier: String, _ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let target = element(identifier)
        scrollTo(target)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "missing \(identifier)", file: file, line: line)
        let shown = "\(target.label) \(target.value.map { "\($0)" } ?? "")"
        let inside = target.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text))
        XCTAssertTrue(shown.contains(text) || inside.count > 0, "\(identifier) shows \(shown)", file: file, line: line)
    }

    private func replace(_ identifier: String, with text: String) {
        let field = element(identifier)
        scrollTo(field)
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        // A double tap selects the word, wherever the cursor would have gone.
        field.tap()
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).doubleTap()
        field.typeText(text)
        XCTAssertEqual(field.value as? String, text)
    }

    private func flip(_ identifier: String) {
        let toggle = app.switches[identifier]
        scrollTo(toggle)
        tap(toggle.switches.firstMatch)
    }

    /// The keyboard leaves little of a page on an iPhone Duo, and an open one doesn't scroll to
    /// what it covers. Return goes on to the next field, and closes it after the last.
    private func closeKeyboard(returns: Int) {
        if XCUIDevice.shared.hinge != nil { app.typeText(String(repeating: "\n", count: returns)) }
    }

    /// Opens the menu of a computer in the sidebar, showing the sidebar first if needed.
    private func hostMenu(_ name: String, _ action: String) {
        let row = app.buttons["host-\(name)"]
        if !row.waitForExistence(timeout: 5) { showComputers() }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1.2)
        tap(app.buttons[action])
    }

    func testHostsSurviveRelaunchEditAndDelete() {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launch(environment: state)
        openComputerForm()
        fill("host-name", with: "kept")
        fill("host-address", with: "kept.invalid")
        fill("host-port", with: "2222")
        fill("host-user", with: "tester")
        closeKeyboard(returns: 2)
        scrollTo(app.switches["tmux-toggle"])
        flip("tmux-toggle")
        scrollTo(element("tmux-name"))
        fill("tmux-name", with: "work")
        closeKeyboard(returns: 1)
        scrollTo(element("host-theme"))
        tap(element("host-theme"))
        tap(app.buttons["Dracula"])
        // A closed iPhone Duo folds the bar away while a page is scrolled.
        if !app.buttons["save-host"].exists { app.swipeDown(velocity: .slow) }
        tap(app.buttons["save-host"])

        app.terminate()
        launch(environment: state)
        XCTAssertTrue(app.buttons["start-host-kept"].waitForExistence(timeout: 30))
        hostMenu("kept", "Edit")
        shows("host-name", "kept")
        shows("host-address", "kept.invalid")
        shows("host-port", "2222")
        shows("host-user", "tester")
        // While it is on screen; the rest is further down.
        replace("host-user", with: "edited")
        closeKeyboard(returns: 2)
        shows("tmux-name", "work")
        shows("host-theme", "Dracula")
        snapshot("host-after-relaunch")
        // With changes to lose, a swipe doesn't close the form.
        app.navigationBars["Edit Computer"].swipeDown()
        tap(app.buttons["save-host"])

        app.terminate()
        launch(environment: state)
        XCTAssertTrue(app.buttons["start-host-kept"].waitForExistence(timeout: 30))
        hostMenu("kept", "Edit")
        shows("host-user", "edited")
        tap(app.buttons["Cancel"])
        hostMenu("kept", "Delete")
        tap(app.buttons["Delete Computer"])

        app.terminate()
        launch(environment: state)
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["start-host-kept"].exists)
    }

    func testSettingsSurviveRelaunch() {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launch(environment: state)
        openSettings("appearance-link")
        flip("match-system")
        tap(element("theme"))
        tap(element("theme-dracula"))
        goBack()
        let larger = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "Increment")).firstMatch
        scrollTo(larger)
        tap(larger)
        scrollTo(app.buttons["Block"])
        tap(app.buttons["Block"])
        goBack()
        scrollTo(element("safety-link"))
        tap(element("safety-link"))
        flip("paste-toggle")
        tap(app.buttons["settings-done"])

        app.terminate()
        launch(environment: state)
        openSettings("appearance-link")
        XCTAssertEqual(app.switches["match-system"].value as? String, "0")
        shows("theme", "Dracula")
        XCTAssertTrue(app.staticTexts["Text size: 15"].exists)
        scrollTo(app.buttons["Block"])
        XCTAssertTrue(app.buttons["Block"].isSelected)
        snapshot("settings-after-relaunch")
        goBack()
        scrollTo(element("safety-link"))
        tap(element("safety-link"))
        XCTAssertEqual(app.switches["paste-toggle"].value as? String, "0")
    }

    func testSplitLayoutSurvivesRelaunch() throws {
        try XCTSkipIf(isNarrow, "iPhone shows one pane at a time and has no split buttons")
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launchPractice(environment: state)
        split("split-right")
        let others = app.descendants(matching: .any).matching(identifier: "terminal-unfocused")
        XCTAssertTrue(others.firstMatch.waitForExistence(timeout: 10))
        app.terminate()
        launch(environment: state)
        XCTAssertTrue(others.firstMatch.waitForExistence(timeout: 30))
        XCTAssertEqual(others.count, 1)
        expectTerminal("guest@practice")
    }
}
