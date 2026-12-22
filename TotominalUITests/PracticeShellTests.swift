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
}
