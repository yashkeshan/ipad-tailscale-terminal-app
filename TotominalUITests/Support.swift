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

    override func tearDown() async throws {
        if testRun?.hasSucceeded == false, app != nil, keyLog.exists {
            let attachment = XCTAttachment(string: keyLog.label)
            attachment.name = "keys-seen-by-the-app"
            add(attachment)
        }
        try await super.tearDown()
    }

    /// The last key presses and commands the app saw, with counters in its first line.
    var keyLog: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "identifier BEGINSWITH %@", "keys")).firstMatch
    }

    func keyCount(_ name: String) -> Int {
        guard keyLog.exists, let line = keyLog.label.split(separator: "\n").first else { return 0 }
        let field = line.split(separator: " ").first { $0.hasPrefix(name + "=") }
        return field.flatMap { Int($0.dropFirst(name.count + 1)) } ?? 0
    }

    /// `typeKey` attaches a hardware keyboard, and after the on-screen keyboard has been used
    /// iPadOS may give the first key to itself while focus moves. This presses Shift, which
    /// does nothing, until the app reports it, so that the key under test is not that first
    /// one. Call it with a terminal focused, before a shortcut that follows typing or a tap
    /// on the terminal. The shortcut itself is never retried.
    func primeHardwareKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        guard !isPhone else { return }
        let before = keyCount("shift")
        for _ in 0..<4 {
            XCUIElement.perform(withKeyModifiers: .shift) {}
            let deadline = Date().addingTimeInterval(3)
            repeat {
                if keyCount("shift") > before { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            } while Date() < deadline
        }
        XCTFail("the app never saw the hardware keyboard", file: file, line: line)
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

    /// The page beside the rows of a list or form. The element's frame starts where its
    /// rows do, so the strip just outside it is page. Where the frame reaches the screen's
    /// edge, a strip just inside it is used.
    func expectPageBackground(
        _ hex: Int, of identifier: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let rows = element(identifier)
        XCTAssertTrue(rows.waitForExistence(timeout: 20), "missing \(rows)", file: file, line: line)
        let wanted = (hex >> 16, (hex >> 8) & 0xFF, hex & 0xFF)
        var seen: [(r: Int, g: Int, b: Int)] = []
        let deadline = Date().addingTimeInterval(10)
        repeat {
            let shot = app.screenshot().image
            // Redrawn so that the pixels are the right way up.
            let upright = UIGraphicsImageRenderer(size: shot.size).image { _ in shot.draw(at: .zero) }
            if let image = upright.cgImage {
                let scale = Double(image.width) / app.frame.width
                let frame = rows.frame
                let x = frame.minX >= 16 ? frame.minX - 8 : frame.minX + 8
                seen = stride(from: 0.04, to: 1.0, by: 0.02).map { fraction in
                    let y = frame.minY + frame.height * fraction
                    return colour(in: image, x: Int(x * scale), y: min(Int(y * scale), image.height - 1))
                }
            }
            if seen.contains(where: {
                abs($0.r - wanted.0) <= 6 && abs($0.g - wanted.1) <= 6 && abs($0.b - wanted.2) <= 6
            }) { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        } while Date() < deadline
        XCTFail("no \(wanted) beside the rows of \(identifier), saw \(seen)", file: file, line: line)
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
