import XCTest

/// Drives the app at a person's pace while `scripts/record-promo.sh` films the simulator.
/// Only the practice shell and made-up computers appear, and the suggestions are the app's
/// own. Skipped unless TOTOMINAL_PROMO is set.
final class PromoVideoTests: AppTestCase {
    private var filming: [String] {
        ["-ui-test-moving", "-ui-test-own-intelligence"] + (isPhone ? [] : ["-ui-test-keyboard-attached"])
    }

    private func begin() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["TOTOMINAL_PROMO"] == nil, "only for filming")
        executionTimeAllowance = 1200
        continueAfterFailure = true
    }

    /// The script cuts the film at these times.
    private func mark(_ name: String) {
        print("PROMO \(Date().timeIntervalSince1970) \(name)")
    }

    private func beat(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Return is typed as text too: as a key press it doesn't always reach the app.
    private func enter(_ line: String) {
        type(line)
        beat(0.3)
        type("\n")
    }

    /// Large enough to read in a small video.
    private func zoom(_ steps: Int) {
        guard !isPhone else { return }
        for _ in 0..<steps { app.typeKey("+", modifierFlags: .command) }
        beat(0.5)
    }

    private func take() {
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
    }

    func test1Suggestions() throws {
        try begin()
        launchPractice(filming + ["-ui-test-dark", "-ui-test-sample-hosts"])
        primeHardwareKeyboard()
        zoom(6)
        enter("cd projects/spinner")
        beat(1)
        mark("suggestions")
        beat(0.5)
        type("git sw")
        beat(1.2)
        if isPhone { tap(app.buttons["suggestion-switch"].firstMatch, timeout: 5) } else { take() }
        beat(0.4)
        type(" fea")
        beat(1.2)
        if isPhone { tap(app.buttons["suggestion-feature/smooth-spin"].firstMatch, timeout: 5) } else { take() }
        beat(0.7)
        type("\n")
        beat(0.8)
        // A tool the app found on the computer.
        type("oll")
        beat(1.2)
        if isPhone { tap(app.buttons["suggestion-ollama"].firstMatch, timeout: 5) } else { take() }
        beat(0.4)
        type(" li")
        beat(1.2)
        if isPhone { tap(app.buttons["suggestion-list"].firstMatch, timeout: 5) } else { take() }
        beat(0.5)
        type("\n")
        beat(2)
        mark("end")
    }

    func test2Panes() throws {
        try begin()
        launchPractice(filming + ["-ui-test-dark", "-ui-test-sample-hosts"])
        primeHardwareKeyboard()
        zoom(4)
        enter("cd projects/spinner")
        enter("git log")
        beat(1)
        mark("panes")
        if isPhone {
            tap(element("new-tab"))
            tap(app.buttons["New Practice Shell"])
            terminal.tap()
            beat(0.5)
            enter("ollama list")
            beat(1)
            enter("nvidia-smi")
            beat(1)
            tap(app.buttons["tab-0"])
            beat(1)
        } else {
            split("split-right")
            beat(0.8)
            enter("ollama list")
            beat(0.8)
            split("split-down")
            beat(0.8)
            enter("nvidia-smi")
            beat(1)
            let divider = element("pane-divider")
            let start = divider.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(forDuration: 0.2, thenDragTo: start.withOffset(CGVector(dx: -170, dy: 0)), withVelocity: 260, thenHoldForDuration: 0.2)
            beat(1)
            tap(app.buttons["pane-enlarge-2"])
            beat(1.2)
            tap(app.buttons["pane-enlarge-2"])
            beat(1)
        }
        mark("end")
    }

    func test3Assistant() throws {
        try begin()
        launchPractice(filming + ["-ui-test-dark", "-ui-test-sample-hosts"])
        primeHardwareKeyboard()
        zoom(6)
        enter("cd projects/spinner")
        beat(1)
        mark("assistant")
        tap(app.buttons["bar-assistant"])
        // The cursor is already there, and a tap on it would bring up the AutoFill menu.
        let field = element("assistant-field")
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        beat(0.6)
        field.typeText(ProcessInfo.processInfo.environment["TOTOMINAL_QUESTION"] ?? "find the biggest files here")
        beat(0.6)
        let ask = app.buttons["assistant-ask"]
        guard ask.waitForExistence(timeout: 8) else {
            print("PROMO-NOTE no Apple Intelligence: \(element("assistant-unavailable").label)")
            return
        }
        ask.tap()
        let use = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "assistant-use-")).firstMatch
        _ = element("assistant-label").waitForExistence(timeout: 60)
        mark("answered")
        beat(2.5)
        use.tap()
        beat(2)
        mark("end")
    }

    func test4Themes() throws {
        try begin()
        launchPractice(filming + ["-ui-test-dark", "-ui-test-sample-hosts", "-ui-test-warmth", "0.05"])
        primeHardwareKeyboard()
        zoom(4)
        enter("cd projects/spinner")
        enter("git log")
        enter("ls")
        beat(1)
        openSettings("appearance-link")
        tap(app.switches["match-system"].switches.firstMatch)
        beat(0.5)
        tap(element("theme"))
        beat(1)
        mark("themes")
        for name in ["totominal-moss", "totominal-ember", "totominal-violet", "totominal-linen", "totominal-dawn"] {
            tap(app.buttons["theme-" + name])
            beat(0.9)
        }
        app.navigationBars.buttons.firstMatch.tap()
        beat(0.5)
        mark("evening")
        let warmth = app.sliders["comfort-warmth"]
        scrollTo(warmth)
        // The preview's words cover the lower edge of an iPhone.
        if isPhone { app.swipeUp(velocity: .slow) }
        beat(0.6)
        warmth.adjust(toNormalizedSliderPosition: 0.95)
        beat(1.2)
        tap(app.buttons["settings-done"])
        beat(1.5)
        mark("end")
    }

    func test5Setup() throws {
        try begin()
        launch(filming + ["-ui-test-light"], skipOnboarding: false)
        XCTAssertTrue(app.buttons["onboarding-setup"].waitForExistence(timeout: 20))
        beat(1)
        mark("setup")
        beat(1)
        tap(app.buttons["onboarding-setup"])
        beat(0.8)
        tap(app.buttons["setup-workstation"])
        beat(1)
        tap(app.buttons["setup-continue"])
        beat(1.5)
        tap(app.buttons["setup-continue"])
        fill("setup-address", with: "spark")
        fill("setup-user", with: "me")
        beat(0.5)
        tap(app.buttons["setup-continue"])
        beat(0.8)
        tap(app.buttons["setup-create-key"])
        beat(1.5)
        mark("end")
    }
}
