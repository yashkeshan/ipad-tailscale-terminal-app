import XCTest

@MainActor
class AppTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func launch(_ arguments: [String] = [], environment: [String: String] = [:]) {
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + arguments
        app.launchEnvironment = environment
        app.launch()
    }

    var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    var terminal: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "terminal").firstMatch
    }

    var transcript: XCUIElement {
        app.staticTexts.matching(identifier: "transcript").firstMatch
    }

    /// Waits until the focused pane shows the text.
    func expectTerminal(
        _ text: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line
    ) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: transcript)
        if XCTWaiter.wait(for: [expectation], timeout: timeout) != .completed {
            let shown = transcript.exists ? transcript.label : "(no transcript)"
            XCTFail("terminal never showed \(text.debugDescription). It shows:\n\(shown.suffix(800))", file: file, line: line)
        }
    }

    /// Types into the focused terminal.
    func type(_ text: String) {
        app.typeText(text)
    }

    func enter() {
        app.typeText("\n")
    }

    /// Keeps a full screen image with the test results.
    func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
