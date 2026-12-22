import XCTest

@MainActor
class AppTestCase: XCTestCase {
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        // One hung test must not block the whole run.
        executionTimeAllowance = 300
        // Landscape keeps the host list beside the terminal on a large iPad.
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
    }

    func launch(_ arguments: [String] = [], environment: [String: String] = [:], skipOnboarding: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (skipOnboarding ? ["-ui-test-skip-onboarding"] : []) + arguments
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

    var ghost: XCUIElement { app.staticTexts.matching(identifier: "ghost").firstMatch }

    /// Launches and opens one practice shell pane.
    func launchPractice(_ arguments: [String] = [], environment: [String: String] = [:]) {
        launch(arguments, environment: environment)
        tap(app.buttons["open-practice"])
        XCTAssertTrue(terminal.waitForExistence(timeout: 30))
        expectTerminal("guest@practice")
        terminal.tap()
    }

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func tap(_ element: XCUIElement, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "missing \(element)", file: file, line: line)
        element.tap()
    }

    func wait(
        for element: XCUIElement, _ format: String, _ value: String, timeout: TimeInterval = 20,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: format, value), object: element)
        if XCTWaiter.wait(for: [expectation], timeout: timeout) != .completed {
            let shown = element.exists ? element.label : "(missing)"
            XCTFail("never \(format) \(value.debugDescription). Shows:\n\(shown.suffix(1200))", file: file, line: line)
        }
    }

    func expectNotInTerminal(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(transcript.label.contains(text), "unexpected \(text)", file: file, line: line)
    }

    func expectGhost(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(for: ghost, "label == %@", "ghost:" + text, file: file, line: line)
    }

    func run(_ command: String) {
        app.typeText(command + "\n")
    }

    func fill(_ identifier: String, with text: String) {
        let field = element(identifier)
        tap(field)
        field.typeText(text)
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

    /// The colour of one pixel of an element's screenshot, counted from its top left.
    private func pixel(of element: XCUIElement, at point: (CGImage) -> (x: Int, y: Int)) -> (r: Int, g: Int, b: Int) {
        guard let image = element.screenshot().image.cgImage else { return (-1, -1, -1) }
        let (x, y) = point(image)
        return colour(in: image, x: x, y: y)
    }

    private func colour(in image: CGImage, x: Int, y: Int) -> (r: Int, g: Int, b: Int) {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    /// Waits until a pixel of the element has the colour. Screenshots are colour managed,
    /// so a small difference is allowed.
    private func expectColour(
        _ hex: Int, of element: XCUIElement, at point: @escaping (CGImage) -> (x: Int, y: Int),
        file: StaticString, line: UInt
    ) {
        XCTAssertTrue(element.waitForExistence(timeout: 20), "missing \(element)", file: file, line: line)
        let wanted = (hex >> 16, (hex >> 8) & 0xFF, hex & 0xFF)
        var found = pixel(of: element, at: point)
        func close() -> Bool {
            abs(found.r - wanted.0) <= 6 && abs(found.g - wanted.1) <= 6 && abs(found.b - wanted.2) <= 6
        }
        let deadline = Date().addingTimeInterval(10)
        while !close() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            found = pixel(of: element, at: point)
        }
        XCTAssertTrue(close(), "background is \(found), expected \(wanted)", file: file, line: line)
    }

    /// An empty part of the terminal, near its bottom trailing corner.
    func expectBackground(_ hex: Int, file: StaticString = #filePath, line: UInt = #line) {
        expectColour(hex, of: terminal, at: { ($0.width - 24, $0.height - 24) }, file: file, line: line)
    }

    /// The page around the rows of a list or form. Where the rows reach the edge, only the
    /// gaps between them show the page, so a strip down the edge is searched for it.
    func expectPageBackground(
        _ hex: Int, of identifier: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let page = element(identifier)
        XCTAssertTrue(page.waitForExistence(timeout: 20), "missing \(page)", file: file, line: line)
        let wanted = (hex >> 16, (hex >> 8) & 0xFF, hex & 0xFF)
        var seen: [(r: Int, g: Int, b: Int)] = []
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if let image = page.screenshot().image.cgImage {
                seen = stride(from: 0.04, to: 1.0, by: 0.02).map { fraction in
                    colour(in: image, x: 8, y: Int(Double(image.height) * fraction))
                }
            }
            if seen.contains(where: {
                abs($0.r - wanted.0) <= 6 && abs($0.g - wanted.1) <= 6 && abs($0.b - wanted.2) <= 6
            }) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        } while Date() < deadline
        XCTFail("no \(wanted) down the edge of \(identifier), saw \(seen)", file: file, line: line)
    }

    /// Hides the on-screen keyboard, so that a screenshot shows the whole app.
    func hideKeyboard() {
        tap(app.buttons["test-hide-keyboard"])
    }

    /// Keeps a full screen image with the test results.
    func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
