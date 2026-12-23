import XCTest

/// The command assistant with a stand-in for Apple Intelligence. Every command in it only
/// prints, and none is ever run.
final class AssistantTests: AppTestCase {
    private func openAssistant() {
        primeHardwareKeyboard()
        app.typeKey("j", modifierFlags: .command)
        XCTAssertTrue(element("assistant-field").waitForExistence(timeout: 10))
    }

    private func start(_ arguments: [String] = []) throws {
        try XCTSkipIf(isPhone, "opens the assistant with Command-J")
        launchPractice(arguments)
    }

    private var use: XCUIElement { app.buttons["assistant-use-echo from-the-assistant"] }

    func testUseTypesTheCommandWithoutRunningIt() throws {
        try start()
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

    func testAStartedLineOnlyAllowsCopying() throws {
        try start()
        type("echo half")
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(app.buttons["assistant-copy-echo from-the-assistant"].waitForExistence(timeout: 10))
        XCTAssertFalse(use.exists)
        XCTAssertTrue(element("assistant-reason").exists)
    }

    func testMatchesWorkWithoutAppleIntelligence() throws {
        try start(["-ui-test-no-intelligence"])
        openAssistant()
        XCTAssertTrue(element("assistant-unavailable").waitForExistence(timeout: 10))
        fill("assistant-field", with: "git status")
        XCTAssertTrue(app.buttons["assistant-use-git status"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["assistant-ask"].exists)
    }

    func testAFailureCanBeRetried() throws {
        try start(["-ui-test-failing-intelligence"])
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        XCTAssertTrue(element("assistant-error").waitForExistence(timeout: 10))
        tap(app.buttons["assistant-retry"])
        XCTAssertTrue(element("assistant-error").waitForExistence(timeout: 10))
    }

    func testAPinnedCommandIsListedInSettings() throws {
        try start()
        openAssistant()
        fill("assistant-field", with: "print some words")
        tap(app.buttons["assistant-ask"])
        tap(app.buttons["assistant-pin-echo from-the-assistant"])
        tap(app.buttons["assistant-close"])
        tap(app.buttons["more"])
        tap(app.buttons["App Settings"])
        let link = element("pinned-link")
        for _ in 0..<6 where !(link.exists && link.isHittable) { app.swipeUp() }
        tap(link)
        XCTAssertTrue(app.staticTexts["echo from-the-assistant"].waitForExistence(timeout: 10))
    }
}
