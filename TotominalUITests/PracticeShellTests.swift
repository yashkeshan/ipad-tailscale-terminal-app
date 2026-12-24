import XCTest

final class PracticeShellTests: AppTestCase {
    func testPracticeShellRunsCommands() {
        launchPractice()
        run("ls")
        expectTerminal("README.txt")
        run("colors")
        expectTerminal("colour 36")
        run("unicode")
        expectTerminal("独")
        snapshot("practice-shell")
    }

    func testFullScreenProgramAndBack() {
        launchPractice()
        run("top")
        expectTerminal("Press q to quit")
        snapshot("full-screen-program")
        type("q")
        expectTerminal("guest@practice")
        expectNotInTerminal("Press q to quit")
    }

    /// The terminal must show the theme's background. The appearance is forced by the app,
    /// since a test can't rely on changing the simulator's setting.
    func testTerminalBackgroundMatchesTheDarkTheme() {
        launchPractice(["-ui-test-dark"])
        expectBackground(0x122231)
        snapshot("theme-dark")
    }

    func testTerminalBackgroundMatchesTheLightTheme() {
        launchPractice(["-ui-test-light"])
        expectBackground(0xFBF4E7)
        snapshot("theme-light")
    }

    /// The one test that changes the simulator's appearance, to cover following the system.
    func testFollowsTheSystemAppearance() throws {
        try XCTSkipIf(isPhone, "on an iPhone simulator the setting arrives late, or only at the next launch")
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        launchPractice()
        let scheme = app.staticTexts.matching(identifier: "scheme").firstMatch
        // First make sure the simulator applied the setting at all.
        wait(for: scheme, "label == %@", "scheme:dark")
        expectBackground(0x122231)
        XCUIDevice.shared.appearance = .light
        wait(for: scheme, "label == %@", "scheme:light")
        expectBackground(0xFBF4E7)
    }

}
