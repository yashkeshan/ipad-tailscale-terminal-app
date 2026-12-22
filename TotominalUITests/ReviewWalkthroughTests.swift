import XCTest

/// Exactly the steps the review notes in docs/APP_STORE.md ask App Review to take.
final class ReviewWalkthroughTests: AppTestCase {
    override func setUp() async throws {
        try await super.setUp()
        XCUIDevice.shared.appearance = .light
    }

    private func noSuggestionChips() -> Bool {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "suggestion-")).count == 0
    }

    func testTheReviewNotesCanBeFollowed() {
        // 1. Open the app and tap "Try the Practice Shell".
        launch(skipOnboarding: false)
        let start = app.buttons["onboarding-practice"]
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        XCTAssertEqual(start.label, "Try the Practice Shell")
        start.tap()
        expectTerminal("guest@practice")
        terminal.tap()

        // 2. Type "git " or "ls ": chips and grey text appear; accepting never runs.
        type("git ")
        XCTAssertTrue(app.buttons["suggestion-status"].waitForExistence(timeout: 20))
        wait(for: ghost, "label != %@", "ghost:")
        tap(app.buttons["suggestion-status"])
        expectTerminal("$ git status")
        expectNotInTerminal("not a git repository")
        type("\n")
        expectTerminal("not a git repository")
        type("ls ")
        XCTAssertTrue(app.buttons["suggestion-projects/"].waitForExistence(timeout: 20))
        wait(for: ghost, "label != %@", "ghost:")
        let grey = String(ghost.label.dropFirst("ghost:".count))
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        expectTerminal("$ ls " + grey)
        type("\n")

        // 3. help, colors, unicode, top and password-demo.
        run("help")
        expectTerminal("Simulated commands")
        run("colors")
        expectTerminal("colour 36")
        run("unicode")
        expectTerminal("Box:")
        run("top")
        expectTerminal("Press q to quit")
        type("q")
        expectTerminal("guest@practice")
        run("password-demo")
        expectTerminal("not shown")
        type("opensesame")
        expectGhost("")
        XCTAssertTrue(noSuggestionChips(), "nothing is suggested at a password prompt")
        type("\n")
        expectTerminal("Nothing was stored")

        // 4. A second tab, then a split. Each pane is its own session.
        tap(element("new-tab"))
        tap(app.buttons["New Practice Shell"])
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 10))
        expectNotInTerminal("Nothing was stored")
        if !isPhone {
            tap(app.buttons["split-right"])
            expectTerminal("guest@practice")
            terminal.tap()
            run("echo split-pane")
            expectTerminal("\nsplit-pane")
        }

        // 5. In Settings, choose another theme.
        tap(app.buttons["more"])
        tap(app.buttons["App Settings"])
        tap(element("light-theme"))
        let dracula = app.buttons["theme-dracula"]
        for _ in 0..<6 where !(dracula.exists && dracula.isHittable) { app.swipeUp() }
        tap(dracula)
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["settings-done"])
        expectBackground(0x282A36)
        snapshot("review-walkthrough")
    }
}
