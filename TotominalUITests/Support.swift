import XCTest

@MainActor
class AppTestCase: XCTestCase {
    /// Seconds between the echo and the output of a practice command.
    static let replyPause = "TOTOMINAL_TEST_REPLY_PAUSE"
    var app: XCUIApplication!

    override func setUp() async throws {
        continueAfterFailure = false
        // One hung test must not block the whole run.
        executionTimeAllowance = 300
        XCUIDevice.shared.hinge?.angle = isOpenDuo ? .pi : 0
        // Landscape keeps the host list beside the terminal on a large iPad.
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
    }

    func launch(_ arguments: [String] = [], environment: [String: String] = [:], skipOnboarding: Bool = true) {
        app = XCUIApplication()
        app.launchArguments = ["-ui-testing"] + (skipOnboarding ? ["-ui-test-skip-onboarding"] : []) + arguments
        app.launchEnvironment = environment
        // TEST_RUNNER_TOTOMINAL_REPLY_PAUSE=0.3 runs any test as if over a network.
        if let pause = ProcessInfo.processInfo.environment["TOTOMINAL_REPLY_PAUSE"], environment[Self.replyPause] == nil {
            app.launchEnvironment[Self.replyPause] = pause
        }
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
    /// iPadOS may give the first key to itself while focus moves. This sends ⌃⌥⌘P, which only
    /// debug builds under test listen for, until the app counts it, so that the key under test
    /// is not that first one. Call it with a terminal focused, before a shortcut that follows
    /// typing or a tap on the terminal. The shortcut itself is never retried.
    ///
    /// The on-screen keyboard leaves only after a second key. Keys can get lost meanwhile, and
    /// the terminal's new size ends a selection, so this first sends keys until it is gone.
    func primeHardwareKeyboard(file: StaticString = #filePath, line: UInt = #line) {
        guard !isPhone else { return }
        guard keyLog.waitForExistence(timeout: 10) else {
            XCTFail("priming: no key log to read; is a terminal focused?", file: file, line: line)
            return
        }
        let screenKeyboard = app.keyboards.firstMatch
        for _ in 0..<4 where screenKeyboard.exists {
            app.typeKey("p", modifierFlags: [.control, .option, .command])
            _ = screenKeyboard.waitForNonExistence(timeout: 2)
        }
        let before = keyCount("prime")
        for _ in 0..<4 {
            app.typeKey("p", modifierFlags: [.control, .option, .command])
            let deadline = Date().addingTimeInterval(3)
            repeat {
                if keyCount("prime") > before { return }
                RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            } while Date() < deadline
        }
        let seen = keyLog.exists ? keyLog.label : "(no key log)"
        XCTFail("priming: sent ⌃⌥⌘P 4 times and the app counted none\n\(seen)", file: file, line: line)
    }

    /// Waits for text to leave the focused pane.
    func expectGone(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        wait(for: transcript, "NOT (label CONTAINS %@)", text, file: file, line: line)
    }

    func expectCount(
        _ count: Int, of query: XCUIElementQuery, file: StaticString = #filePath, line: UInt = #line
    ) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "count == %d", count), object: query)
        if XCTWaiter.wait(for: [expectation], timeout: 10) != .completed {
            XCTFail("\(query.count) elements, expected \(count)", file: file, line: line)
        }
    }

    func expectHittable(
        _ hittable: Bool, _ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: hittable ? "hittable == TRUE" : "hittable == FALSE"), object: element)
        if XCTWaiter.wait(for: [expectation], timeout: 10) != .completed {
            XCTFail("\(element) is \(hittable ? "not " : "")hittable", file: file, line: line)
        }
    }

    var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// TEST_RUNNER_TOTOMINAL_DUO_OPEN=1 runs the tests on the inner screen of an iPhone Duo.
    var isOpenDuo: Bool {
        XCUIDevice.shared.hinge != nil && ProcessInfo.processInfo.environment["TOTOMINAL_DUO_OPEN"] != nil
    }

    /// Whether `typeKey` reaches apps. On an iPhone Duo simulator it reaches none, not even
    /// Contacts.
    var hasHardwareKeys: Bool { XCUIDevice.shared.hinge == nil }

    /// One pane at a time, and the computers on a page of their own.
    var isNarrow: Bool { isPhone && !isOpenDuo }

    var terminal: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "terminal").firstMatch
    }

    var unfocusedPanes: XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "terminal-unfocused")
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

    /// Down the page, then back up for something passed while the page was still moving.
    func scrollTo(_ element: XCUIElement) {
        // Slowly, since a fast swipe flies past what it looks for.
        for turn in 0..<20 where !(element.exists && element.isHittable) {
            if turn < 10 { app.swipeUp(velocity: .slow) } else { app.swipeDown(velocity: .slow) }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        }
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

    /// Opens the settings, and one of their pages.
    func openSettings(_ page: String? = nil) {
        tap(app.buttons["more"])
        let settings = app.buttons["App Settings"]
        // With large text the menu scrolls.
        if !settings.waitForExistence(timeout: 5) { app.buttons["Clear"].swipeUp() }
        tap(settings)
        XCTAssertTrue(element("settings-form").waitForExistence(timeout: 10))
        guard let page else { return }
        let row = element(page)
        scrollTo(row)
        tap(row)
    }

    /// Makes a key on the keys page and opens it.
    func createAndOpenKey(_ name: String) {
        fill("key-name", with: name)
        tap(app.buttons["generate-key"])
        let row = element("key-row-\(name)")
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        // The list makes room for it and the keyboard goes, so wait until it stands still.
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 10), "the keyboard would hide the new key")
        var last = CGRect.null
        for _ in 0..<20 where row.frame != last {
            last = row.frame
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        tap(row)
        XCTAssertTrue(element("public-key").waitForExistence(timeout: 20))
    }

    /// On a phone the computers are behind the back button, and on an open iPhone Duo behind
    /// the sidebar's.
    func showComputers() {
        let sidebar = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "sidebar")).firstMatch
        if isOpenDuo { tap(sidebar) } else if isPhone { goBack() }
    }

    /// A closed iPhone Duo folds the bar away while a page is scrolled. The page before has it.
    func closeSettings() {
        if !app.buttons["settings-done"].waitForExistence(timeout: 3) { goBack() }
        tap(app.buttons["settings-done"])
    }

    func goBack() {
        // An iPhone Duo has the button in the column below the clock, and the one of the page
        // in front comes last.
        let aside = app.buttons.matching(identifier: "BackButton")
        guard XCUIDevice.shared.hinge != nil, aside.firstMatch.waitForExistence(timeout: 5) else {
            return tap(app.navigationBars.buttons.firstMatch)
        }
        tap(aside.element(boundBy: aside.count - 1))
    }

    /// From the button that adds a computer to the plain form, through the guide.
    func openComputerForm(from button: String = "start-add-host") {
        tap(app.buttons[button])
        tap(app.buttons["setup-manual"])
        XCTAssertTrue(element("host-address").waitForExistence(timeout: 10))
    }

    /// Picks an item of the toolbar's Split menu.
    func split(_ item: String) {
        tap(app.buttons["split"])
        tap(app.buttons[item])
    }

    func run(_ command: String) {
        app.typeText(command + "\n")
    }

    func fill(_ identifier: String, with text: String) {
        let field = element(identifier)
        tap(field)
        // On the inner screen of an iPhone Duo little of a page is left above the keyboard, and
        // it doesn't scroll at its top (Contacts doesn't either). Return goes to the next field.
        if isOpenDuo, field.value(forKey: "hasKeyboardFocus") as? Bool != true { app.typeText("\n") }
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

    /// Waits until text is drawn in the terminal's first rows. Looks at the picture, because
    /// the transcript comes from the emulator and is right even when the view shows another place.
    func expectTextDrawnAtTheTop(file: StaticString = #filePath, line: UInt = #line) {
        let deadline = Date().addingTimeInterval(10)
        var drawn = 0
        repeat {
            drawn = pixelsDrawnAtTheTop()
            if drawn > 60 { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        } while Date() < deadline
        snapshot("nothing-at-the-top")
        XCTFail("only \(drawn) pixels are drawn at the top of the terminal", file: file, line: line)
    }

    private func pixelsDrawnAtTheTop() -> Int {
        let picture = terminal.screenshot().image
        let width = Int(picture.size.width / 2), height = 40
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Drawn again, since the picture of an iPad on its side may be stored upright.
        let strip = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { _ in
            picture.draw(in: CGRect(origin: .zero, size: picture.size))
        }
        guard let image = strip.cgImage, let context = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return -1 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let empty = bytes.suffix(4).map { Int($0) }
        return stride(from: 0, to: bytes.count, by: 4).count { start in
            (0..<3).reduce(0) { $0 + abs(Int(bytes[start + $1]) - empty[$1]) } > 90
        }
    }

    /// The page colour of a list or form, judged by how much of the element's own picture has
    /// it, so that orientation and where the rows are don't matter. The colour of the theme
    /// before must not cover that much.
    func expectPageColour(
        _ hex: Int, not previous: Int, of identifier: String, share: Double,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let page = element(identifier)
        XCTAssertTrue(page.waitForExistence(timeout: 20), "missing \(page)", file: file, line: line)
        var seen: [[Int]] = []
        func part(_ hex: Int) -> Double {
            let wanted = [hex >> 16, (hex >> 8) & 0xFF, hex & 0xFF]
            let near = seen.filter { colour in zip(colour, wanted).allSatisfy { abs($0 - $1) <= 6 } }
            return Double(near.count) / Double(max(seen.count, 1))
        }
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if let image = page.screenshot().image.cgImage {
                seen = (0..<1600).map { index in
                    let found = colour(
                        in: image, x: (index % 40 * 2 + 1) * image.width / 80,
                        y: (index / 40 * 2 + 1) * image.height / 80)
                    return [found.r, found.g, found.b]
                }
            }
            if part(hex) >= share && part(previous) < share { return }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        } while Date() < deadline
        let common = Dictionary(grouping: seen, by: { $0 }).mapValues(\.count)
            .sorted { $0.value > $1.value }.prefix(6)
        XCTFail(
            "\(identifier): page colour in \(part(hex)), previous in \(part(previous)), wanted \(share). "
                + "Most common of \(seen.count): \(common.map { "\($0.key) x\($0.value)" })",
            file: file, line: line)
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
