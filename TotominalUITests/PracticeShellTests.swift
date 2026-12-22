import XCTest

final class PracticeShellTests: AppTestCase {
    func testPracticeShellRunsCommands() {
        launch()
        XCTAssertTrue(terminal.waitForExistence(timeout: 30))
        expectTerminal("guest@practice")
        terminal.tap()
        type("ls")
        enter()
        expectTerminal("README.txt")
        type("colors")
        enter()
        expectTerminal("colour 36")
        type("unicode")
        enter()
        expectTerminal("蛍")
        snapshot("practice-shell")
    }

    /// The terminal must show the theme's background, also after the theme changes.
    func testTerminalBackgroundMatchesTheTheme() {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        launch()
        XCTAssertTrue(terminal.waitForExistence(timeout: 30))
        expectTerminal("guest@practice")
        expectBackground(0x140C2B)
        snapshot("theme-dark")
        XCUIDevice.shared.appearance = .light
        expectBackground(0xFBF8FF)
        snapshot("theme-light")
    }
}
