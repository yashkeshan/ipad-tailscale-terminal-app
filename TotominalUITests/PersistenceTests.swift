import XCTest

/// What is still there after the app is closed and opened again. All names are made up.
final class PersistenceTests: AppTestCase {
    private func scrollTo(_ element: XCUIElement) {
        for _ in 0..<5 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
    }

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
        // Tapping the far end puts the cursor after the text.
        field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + text)
    }

    private func flip(_ identifier: String) {
        let toggle = app.switches[identifier]
        scrollTo(toggle)
        tap(toggle.switches.firstMatch)
    }

    /// Opens the menu of a computer in the sidebar, showing the sidebar first if needed.
    private func hostMenu(_ name: String, _ action: String) {
        let row = app.buttons["host-\(name)"]
        if !row.waitForExistence(timeout: 5) {
            app.navigationBars.buttons.firstMatch.tap()
        }
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.press(forDuration: 1.2)
        tap(app.buttons[action])
    }

    func testHostsSurviveRelaunchEditAndDelete() {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launch(environment: state)
        tap(app.buttons["start-add-host"])
        fill("host-name", with: "kept")
        fill("host-address", with: "kept.invalid")
        replace("host-port", with: "2222")
        fill("host-user", with: "tester")
        scrollTo(app.switches["tmux-toggle"])
        flip("tmux-toggle")
        replace("tmux-name", with: "work")
        scrollTo(element("host-theme"))
        tap(element("host-theme"))
        tap(app.buttons["Dracula"])
        tap(app.buttons["save-host"])

        app.terminate()
        launch(environment: state)
        XCTAssertTrue(app.buttons["start-host-kept"].waitForExistence(timeout: 30))
        hostMenu("kept", "Edit")
        shows("host-name", "kept")
        shows("host-address", "kept.invalid")
        shows("host-port", "2222")
        shows("host-user", "tester")
        shows("tmux-name", "work")
        shows("host-theme", "Dracula")
        snapshot("host-after-relaunch")
        app.swipeDown()
        app.swipeDown()
        replace("host-user", with: "edited")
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

    private func openSettings() {
        tap(app.buttons["more"])
        tap(app.buttons["App Settings"])
        XCTAssertTrue(element("settings-form").waitForExistence(timeout: 10))
    }

    func testSettingsSurviveRelaunch() {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launch(environment: state)
        openSettings()
        flip("match-system")
        tap(element("theme"))
        tap(element("theme-dracula"))
        app.navigationBars.buttons.firstMatch.tap()
        let larger = app.buttons.matching(NSPredicate(format: "identifier ENDSWITH %@", "Increment")).firstMatch
        scrollTo(larger)
        tap(larger)
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Cursor")).firstMatch)
        tap(app.buttons["Block"])
        flip("paste-toggle")
        tap(app.buttons["settings-done"])

        app.terminate()
        launch(environment: state)
        openSettings()
        XCTAssertEqual(app.switches["match-system"].value as? String, "0")
        shows("theme", "Dracula")
        XCTAssertTrue(app.staticTexts["Text size: 15"].exists)
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Block", "Block")).firstMatch.exists)
        snapshot("settings-after-relaunch")
        scrollTo(app.switches["paste-toggle"])
        XCTAssertEqual(app.switches["paste-toggle"].value as? String, "0")
    }

    func testSplitLayoutSurvivesRelaunch() throws {
        try XCTSkipIf(isPhone, "iPhone shows one pane at a time and has no split buttons")
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        launchPractice(environment: state)
        tap(app.buttons["split-right"])
        let others = app.descendants(matching: .any).matching(identifier: "terminal-unfocused")
        XCTAssertTrue(others.firstMatch.waitForExistence(timeout: 10))
        app.terminate()
        launch(environment: state)
        XCTAssertTrue(others.firstMatch.waitForExistence(timeout: 30))
        XCTAssertEqual(others.count, 1)
        expectTerminal("guest@practice")
    }
}
