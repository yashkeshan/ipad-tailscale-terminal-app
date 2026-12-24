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

    /// `clear` erases the history as well. The view must come back up to the prompt with it.
    func testClearShowsThePromptAgain() {
        launchPractice(environment: [Self.replyPause: "0.3"])
        run("seq 200")
        expectTerminal("\n200")
        run("clear")
        wait(for: transcript, "label BEGINSWITH %@", "guest@practice")
        expectTextDrawnAtTheTop()
        snapshot("cleared")
        // Later output is followed again.
        run("seq 150")
        expectTerminal("\n150")
        expectTextDrawnAtTheTop()
    }

    func testClearShortcutLeavesTheHistory() throws {
        try XCTSkipIf(isPhone, "uses the Command-K shortcut")
        launchPractice()
        run("seq 200")
        expectTerminal("\n200")
        primeHardwareKeyboard()
        terminal.swipeDown()
        app.typeKey("k", modifierFlags: .command)
        wait(for: transcript, "label BEGINSWITH %@", "guest@practice")
        expectTextDrawnAtTheTop()
    }

    /// Starting over erases the history in another way than `clear`, and ⌃L keeps it.
    func testResetAndControlLShowThePromptAgain() {
        launchPractice(["-ui-test-key-row"], environment: [Self.replyPause: "0.3"])
        run("seq 200")
        expectTerminal("\n200")
        run("reset")
        wait(for: transcript, "label BEGINSWITH %@", "guest@practice")
        expectTextDrawnAtTheTop()
        run("seq 200")
        expectTerminal("\n200")
        terminal.swipeDown()
        tap(app.buttons["key-Control"])
        type("l")
        wait(for: transcript, "label BEGINSWITH %@", "guest@practice")
        expectTextDrawnAtTheTop()
    }

    /// Whatever changes the terminal's size or hides it, the view stays at the newest line, or
    /// on the line it was scrolled back to.
    func testTheViewKeepsItsPlace() {
        launchPractice()
        run("seq 200")
        expectTerminal("\n200")
        expectNewestLine("at the start")
        goThroughChanges { expectNewestLine($0) }
        run("top")
        expectTerminal("Press q")
        type("q")
        expectTerminal("\n200")
        expectNewestLine("after a full-screen program")

        terminal.swipeDown()
        terminal.swipeDown()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        guard let above = place?.above, above > 0 else { return XCTFail("didn't scroll back") }
        goThroughChanges { expectPlace($0) { $0.above == above } }
    }

    /// Rows the view is above the newest line, and points of the screen still below it.
    private var place: (above: Int, below: Int)? {
        let boxes = app.descendants(matching: .any).matching(identifier: "terminal-place").allElementsBoundByIndex
        // Of several panes, the first is the one these tests watch.
        let numbers = (boxes.first?.value as? String)?.split(separator: " ").compactMap { Int($0) } ?? []
        return numbers.count == 2 ? (numbers[0], numbers[1]) : nil
    }

    private func expectNewestLine(_ when: String, file: StaticString = #filePath, line: UInt = #line) {
        expectPlace(when, file: file, line: line) { $0 == (0, 0) }
    }

    private func expectPlace(
        _ when: String, file: StaticString = #filePath, line: UInt = #line, _ isRight: ((above: Int, below: Int)) -> Bool
    ) {
        // It must hold once everything has settled, not only on the way there.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        guard let place else { return XCTFail("no place \(when)", file: file, line: line) }
        XCTAssertTrue(isRight(place), "\(when): \(place)", file: file, line: line)
    }

    private func goThroughChanges(_ check: (String) -> Void) {
        let upright = UIDeviceOrientation.portrait, onItsSide = UIDeviceOrientation.landscapeLeft
        if !isPhone {
            primeHardwareKeyboard()
            check("without the on-screen keyboard")
            for _ in 0..<3 { app.typeKey("+", modifierFlags: .command) }
            check("with larger text")
            for _ in 0..<3 { app.typeKey("-", modifierFlags: .command) }
            check("with smaller text")
        }
        XCUIDevice.shared.orientation = isPhone ? onItsSide : upright
        check("turned")
        XCUIDevice.shared.orientation = isPhone ? upright : onItsSide
        check("turned back")
        if !isNarrow {
            split("split-right")
            check("beside another pane")
            // The new pane's button is the one further right.
            let close = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "pane-close-"))
            close.allElementsBoundByIndex.max { $0.frame.minX < $1.frame.minX }?.tap()
            check("alone again")
            tap(terminal)
        }
        tap(app.buttons["find"])
        check("with Find open")
        tap(app.buttons["find-done"])
        check("with Find closed")
        openSettings()
        check("behind the settings")
        tap(app.buttons["settings-done"])
        check("after the settings")
        tap(element("new-tab"))
        tap(app.buttons["New Practice Shell"])
        expectTerminal("guest@practice")
        tap(app.buttons.matching(identifier: "tab-0").firstMatch)
        check("after another tab")
        tap(app.buttons["close-tab-1"])
        check("as the only tab")
        tap(terminal)
        check("touched")
    }

    /// Typing brings a view that was scrolled back to the prompt, and so must the app's own keys.
    func testKeyRowReturnsToThePrompt() {
        launchPractice(["-ui-test-key-row"])
        run("seq 200")
        expectTerminal("\n200")
        terminal.swipeDown()
        terminal.swipeDown()
        tap(app.buttons["key-Up arrow"])
        expectTerminal("$ seq 200")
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
