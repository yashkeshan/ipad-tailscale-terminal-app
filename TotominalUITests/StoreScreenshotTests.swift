import XCTest

/// App Store screenshots. Only the practice shell and made-up computers appear.
final class StoreScreenshotTests: AppTestCase {
    override func setUp() async throws {
        try await super.setUp()
        XCUIDevice.shared.appearance = .dark
    }

    override func tearDown() async throws {
        XCUIDevice.shared.appearance = .light
    }

    func test1TabsAndSplitPanes() {
        launchPractice()
        run("cd projects/lantern")
        run("git log")
        expectTerminal("First flight")
        tap(element("new-tab"))
        tap(app.buttons["Practice Shell"].firstMatch)
        terminal.tap()
        run("ollama list")
        expectTerminal("llama3.2")
        if !isPhone {
            tap(app.buttons["split-right"])
            expectTerminal("guest@practice")
            run("nvidia-smi")
            expectTerminal("Practice GPU")
            tap(app.buttons["split-down"])
            expectTerminal("guest@practice")
        }
        run("colors")
        expectTerminal("colour 36")
        snapshot("store-1-sessions")
    }

    func test2Suggestion() {
        launchPractice()
        run("cd projects/lantern")
        run("git status")
        run("cat main.py")
        expectTerminal("hello from the lantern")
        type("git sw")
        expectGhost("itch")
        snapshot("store-2-suggestions")
    }

    func test3ThemePicker() {
        launchPractice()
        tap(app.buttons["more"])
        tap(app.buttons["Settings"])
        tap(element("dark-theme"))
        XCTAssertTrue(app.buttons["theme-totominal-dusk"].waitForExistence(timeout: 10))
        snapshot("store-3-themes")
    }

    func test4HostList() {
        launch(["-ui-test-sample-hosts"])
        if isPhone {
            tap(app.navigationBars.buttons.firstMatch)
            XCTAssertTrue(element("host-studio").waitForExistence(timeout: 10))
        } else {
            tap(app.buttons["open-practice"])
            expectTerminal("guest@practice")
            XCTAssertTrue(element("host-studio").waitForExistence(timeout: 10))
        }
        snapshot("store-4-hosts")
    }

    func test5Keys() {
        launch()
        tap(app.buttons["start-add-host"])
        tap(app.buttons["Key"])
        tap(element("manage-keys"))
        fill("key-name", with: "my-ipad")
        tap(app.buttons["generate-key"])
        tap(element("key-row-my-ipad"))
        XCTAssertTrue(element("public-key").waitForExistence(timeout: 10))
        snapshot("store-5-keys")
    }
}
