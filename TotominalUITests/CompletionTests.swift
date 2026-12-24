import XCTest

final class CompletionTests: AppTestCase {
    func testRightArrowTakesTheGhostText() throws {
        try XCTSkipUnless(hasHardwareKeys, "needs hardware keys")
        launchPractice()
        type("git stat")
        expectGhost("us")
        snapshot("completion-ghost-text")
        app.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        expectTerminal("$ git status")
        // Accepting never presses Return.
        expectNotInTerminal("not a git repository")
        type("\n")
        expectTerminal("not a git repository")
    }

    func testTappingChipsCompletesPathsAndBranches() {
        launchPractice()
        type("cat REA")
        tap(app.buttons["suggestion-README.txt"])
        expectTerminal("$ cat README.txt")
        type("\n")
        expectTerminal("Welcome to the practice shell.")
        run("cd projects/spinner")
        type("cat ma")
        XCTAssertTrue(app.buttons["suggestion-main.py"].waitForExistence(timeout: 20))
        snapshot("completion-suggestion-bar")
        tap(app.buttons["suggestion-main.py"])
        type("\n")
        expectTerminal("hello from the spinner")
        type("git switch fea")
        expectGhost("ture/smooth-spin")
    }

    func testHistoryIsSuggestedAndPasswordsAreNot() {
        launchPractice()
        run("echo remember-this")
        expectTerminal("\nremember-this")
        type("ec")
        expectGhost("ho remember-this")
        if hasHardwareKeys {
            app.typeKey("c", modifierFlags: .control)
        } else {
            type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2))
        }
        run("password-demo")
        expectTerminal("not shown")
        type("opensesame")
        expectGhost("")
        XCTAssertFalse(app.buttons["suggestion-opensesame"].exists)
        type("\n")
        expectTerminal("Nothing was stored")
        expectNotInTerminal("opensesame")
        type("ope")
        expectTerminal("$ ope")
        XCTAssertFalse(app.buttons["suggestion-opensesame"].exists)
        expectGhost("")
    }

    func testSuggestionsCanBeTurnedOff() {
        launchPractice()
        openSettings("suggestions-link")
        for toggle in ["ghost-toggle", "bar-toggle"] {
            let control = app.switches[toggle].switches.firstMatch
            scrollTo(control)
            tap(control)
        }
        tap(app.buttons["settings-done"])
        terminal.tap()
        type("git sta")
        expectTerminal("$ git sta")
        expectGhost("")
        XCTAssertFalse(app.buttons["suggestion-status"].exists)
    }
}
