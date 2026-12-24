import XCTest

/// The command assistant with a stand-in for Apple Intelligence. Every command in it only
/// prints, and none is ever run.
final class AssistantTests: AppTestCase {
    private func openAssistant() {
        if isPhone {
            tap(app.buttons["bar-assistant"])
        } else {
            primeHardwareKeyboard()
            app.typeKey("j", modifierFlags: .command)
        }
        XCTAssertTrue(element("assistant-field").waitForExistence(timeout: 10))
    }

    private var use: XCUIElement { app.buttons["assistant-use-echo from-the-assistant"] }

    func testUseTypesTheCommandWithoutRunningIt() {
        launchPractice()
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        XCTAssertTrue(element("assistant-label").exists)
        // Wrapping around a command is removed.
        XCTAssertTrue(app.buttons["assistant-use-pwd"].exists)
        snapshot("assistant")
        use.tap()
        expectTerminal("$ echo from-the-assistant")
        expectNotInTerminal("\nfrom-the-assistant")
    }

    func testTheKeyboardMakesRoomForTheAnswers() {
        launchPractice()
        tap(app.buttons["bar-assistant"])
        fill("assistant-field", with: "print some words")
        // An iPad's simulator may think it has a keyboard attached, and then shows none.
        let keyboard = app.keyboards.firstMatch
        let hadKeyboard = keyboard.exists
        if isPhone { XCTAssertTrue(hadKeyboard) }
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(use.waitForExistence(timeout: 10))
        XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        XCTAssertTrue(use.isHittable)
        snapshot("assistant-answers")
        tap(app.buttons["assistant-clear"])
        if hadKeyboard { XCTAssertTrue(keyboard.waitForExistence(timeout: 5)) }
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        tap(use)
        expectTerminal("$ echo from-the-assistant")
        // The terminal has the keys again.
        if hadKeyboard { XCTAssertTrue(keyboard.waitForExistence(timeout: 5)) }
        type(" typed-after")
        expectTerminal("$ echo from-the-assistant typed-after")
    }

    func testAStartedLineOnlyAllowsCopying() {
        launchPractice()
        type("echo half")
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(app.buttons["assistant-copy-echo from-the-assistant"].waitForExistence(timeout: 10))
        XCTAssertFalse(use.exists)
        XCTAssertTrue(element("assistant-reason").exists)
    }

    func testMatchesWorkWithoutAppleIntelligence() {
        launchPractice(["-ui-test-no-intelligence"])
        openAssistant()
        XCTAssertTrue(element("assistant-unavailable").waitForExistence(timeout: 10))
        fill("assistant-field", with: "git status")
        XCTAssertTrue(app.buttons["assistant-use-git status"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["assistant-ask"].exists)
    }

    func testAFailureCanBeRetried() {
        launchPractice(["-ui-test-failing-intelligence"])
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(element("assistant-error").waitForExistence(timeout: 10))
        tap(app.buttons["assistant-retry"])
        XCTAssertTrue(element("assistant-error").waitForExistence(timeout: 10))
    }

    func testAPinnedCommandIsListedInSettings() {
        launchPractice()
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        tap(app.buttons["assistant-pin-echo from-the-assistant"])
        tap(app.buttons["assistant-close"])
        openSettings("assistant-link")
        tap(element("pinned-link"))
        XCTAssertTrue(app.staticTexts["echo from-the-assistant"].waitForExistence(timeout: 10))
    }
}
