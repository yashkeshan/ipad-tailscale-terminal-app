import XCTest

/// Pictures for the App Store and the website. Only the practice shell and made-up computers
/// appear. With TOTOMINAL_PROMO set the assistant's answers are Apple Intelligence's own.
final class StoreScreenshotTests: AppTestCase {
    private let ownIntelligence = ProcessInfo.processInfo.environment["TOTOMINAL_PROMO"] != nil
    private var asInUse: [String] {
        ["-ui-test-sample-hosts"] + (isPhone ? [] : ["-ui-test-keyboard-attached"])
    }

    private func settle(_ seconds: TimeInterval = 1) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    /// Large enough to read in a small picture.
    private func zoom(_ steps: Int) {
        guard !isPhone else { return }
        for _ in 0..<steps { app.typeKey("+", modifierFlags: .command) }
        settle(0.5)
    }

    func test1Suggestions() {
        launchPractice(asInUse + ["-ui-test-dark"])
        primeHardwareKeyboard()
        zoom(8)
        run("ollama list")
        run("cd projects/spinner")
        // These would break in the middle of a word on a narrow screen.
        if !isPhone {
            run("git status")
            run("git branch")
        }
        run("git log")
        run("ls")
        expectTerminal("requirements.txt")
        type("git switch fea")
        expectGhost("ture/smooth-spin")
        settle()
        snapshot("store-1-suggestions")
    }

    func test2Panes() {
        launchPractice(asInUse + ["-ui-test-dark"])
        primeHardwareKeyboard()
        zoom(3)
        run("cd projects/spinner")
        run("git log")
        expectTerminal("First spin")
        run("cat main.py")
        run("git status")
        if isPhone {
            tap(element("new-tab"))
            tap(app.buttons["New Practice Shell"])
            terminal.tap()
        } else {
            split("split-right")
            expectTerminal("guest@practice")
        }
        run("ollama list")
        expectTerminal("llama3.2")
        run("ollama ps")
        if !isPhone {
            split("split-down")
            expectTerminal("guest@practice")
        }
        run("nvidia-smi")
        expectTerminal("Practice GPU")
        run("docker ps")
        expectTerminal("webui")
        settle()
        snapshot("store-2-panes")
    }

    func test3Assistant() {
        launchPractice(asInUse + ["-ui-test-dark"] + (ownIntelligence ? ["-ui-test-own-intelligence"] : []))
        primeHardwareKeyboard()
        zoom(6)
        run("cd projects/spinner")
        run("ls")
        tap(app.buttons["bar-assistant"])
        fill("assistant-field", with: ProcessInfo.processInfo.environment["TOTOMINAL_QUESTION"] ?? "find the biggest files here")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(element("assistant-label").waitForExistence(timeout: 60))
        let hide = app.keyboards.buttons["Hide keyboard"]
        if hide.exists {
            hide.tap()
        } else if app.keyboards.firstMatch.exists {
            // Dragging the answers down over the keyboard puts it away. At the top of the list
            // the same drag would close the sheet, so scroll a little first.
            func at(_ y: Double) -> XCUICoordinate { app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: y)) }
            at(0.5).press(forDuration: 0.05, thenDragTo: at(0.35), withVelocity: .slow, thenHoldForDuration: 0.2)
            at(0.36).press(forDuration: 0.05, thenDragTo: at(0.95), withVelocity: .slow, thenHoldForDuration: 0.1)
        }
        settle(2)
        snapshot("store-3-assistant")
    }

    func test4AddAComputer() {
        launch(["-ui-test-light"], skipOnboarding: false)
        tap(app.buttons["onboarding-setup"])
        tap(app.buttons["setup-workstation"])
        settle()
        snapshot("store-4-add-a-computer")
    }

    func test5Computers() {
        launch(["-ui-test-sample-hosts", "-ui-test-light"])
        XCTAssertTrue(app.buttons["start-add-host"].waitForExistence(timeout: 20))
        settle()
        snapshot("store-5-computers")
    }

    func test6Themes() {
        launchPractice(asInUse + ["-ui-test-dark"])
        openSettings("appearance-link")
        tap(element("dark-theme"))
        XCTAssertTrue(app.buttons["theme-totominal-dusk"].waitForExistence(timeout: 10))
        settle()
        snapshot("store-6-themes")
    }

    func test7Evening() {
        launchPractice(asInUse + ["-ui-test-light", "-ui-test-warmth", "0.8"])
        primeHardwareKeyboard()
        zoom(6)
        run("ollama list")
        run("cd projects/spinner")
        run("git log")
        run("ls")
        expectTerminal("requirements.txt")
        settle()
        snapshot("store-7-evening")
    }

    func test8Keys() {
        launch(["-ui-test-light"])
        openComputerForm()
        tap(app.buttons["Key"])
        tap(element("manage-keys"))
        createAndOpenKey(isPhone ? "my-iphone" : "my-ipad")
        settle()
        snapshot("store-8-keys")
    }
}
