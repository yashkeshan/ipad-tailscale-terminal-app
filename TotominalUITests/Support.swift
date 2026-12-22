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

    /// The colour near the bottom trailing corner of the terminal, which holds no text.
    func terminalBackground() -> (r: Int, g: Int, b: Int) {
        guard let image = terminal.screenshot().image.cgImage else { return (-1, -1, -1) }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let x = image.width - 24, y = image.height - 24
        context.draw(image, in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
        return (Int(pixel[0]), Int(pixel[1]), Int(pixel[2]))
    }

    func expectBackground(_ hex: Int, file: StaticString = #filePath, line: UInt = #line) {
        let wanted = (hex >> 16, (hex >> 8) & 0xFF, hex & 0xFF)
        var found = terminalBackground()
        // Screenshots are colour managed, so allow a small difference.
        func close() -> Bool {
            abs(found.r - wanted.0) <= 6 && abs(found.g - wanted.1) <= 6 && abs(found.b - wanted.2) <= 6
        }
        let deadline = Date().addingTimeInterval(10)
        while !close() && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            found = terminalBackground()
        }
        XCTAssertTrue(close(), "background is \(found), expected \(wanted)", file: file, line: line)
    }

    /// Keeps a full screen image with the test results.
    func snapshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
