import XCTest

final class PracticeShellTests: AppTestCase {
    func testPracticeShellRunsCommands() {
        launchPractice()
        run("ls")
        expectTerminal("README.txt")
        run("colors")
        expectTerminal("colour 36")
        run("unicode")
        expectTerminal("蛍")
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

    /// The terminal must show the theme's background, also after the theme changes.
    func testTerminalBackgroundMatchesTheTheme() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        launchPractice()
        expectBackground(0x140C2B)
        snapshot("theme-dark")
        XCUIDevice.shared.appearance = .light
        expectBackground(0xFBF8FF)
        snapshot("theme-light")
    }
}
