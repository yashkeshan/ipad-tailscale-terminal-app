import XCTest

/// iPhone Duo: a phone when closed, and room for a sidebar, splits and windows when open.
final class DuoTests: AppTestCase {
    private var hinge: XCUIHinge!

    override func setUp() async throws {
        try await super.setUp()
        hinge = XCUIDevice.shared.hinge
        try XCTSkipIf(hinge == nil, "needs an iPhone Duo")
        hinge.angle = 0
    }

    private func settle() { RunLoop.current.run(until: Date().addingTimeInterval(2)) }

    private func fold(_ angle: Double, _ picture: String) {
        hinge.angle = angle
        settle()
        snapshot(picture)
    }

    private func turn(_ orientation: UIDeviceOrientation, _ picture: String) {
        XCUIDevice.shared.orientation = orientation
        settle()
        snapshot(picture)
    }

    /// Everything in the bar can be reached, and nothing of it lies on top of something else.
    private func expectWholeBar(line: UInt = #line) {
        let parts = ["tab-0", "close-tab-0", "new-tab", "find", "more"].map { app.buttons[$0].firstMatch }
        for part in parts { expectHittable(true, part, line: line) }
        let strip = parts[1].frame.union(parts[0].frame)
        XCTAssertLessThanOrEqual(strip.maxX, parts[2].frame.minX + 1, "the tab is cut off", line: line)
        for part in parts.dropFirst(3) {
            XCTAssertFalse(part.frame.intersects(strip.union(parts[2].frame)), "\(part) covers the tabs", line: line)
        }
    }

    func testFoldingKeepsTheSessionAndUsesTheRoom() {
        launchPractice(["-ui-test-sample-hosts"])
        run("seq 60")
        expectTerminal("\n60")
        snapshot("duo-a-closed")
        expectWholeBar()
        XCTAssertFalse(app.buttons["split"].exists)
        turn(.landscapeLeft, "duo-b-closed-on-its-side")
        expectWholeBar()
        XCUIDevice.shared.orientation = .portrait

        fold(.pi, "duo-c-open")
        expectWholeBar()
        expectTerminal("\n60")
        split("split-right")
        expectTerminal("Type help to see")
        // Fills most of the row, so that any passing narrower width would cut it.
        type("echo a line kept whole")
        expectCount(1, of: unfocusedPanes)
        snapshot("duo-d-open-split")
        expectWholeBar()
        turn(.landscapeLeft, "duo-e-open-turned")
        expectWholeBar()
        turn(.landscapeRight, "duo-f-open-turned-back")
        expectWholeBar()
        fold(.pi / 2, "duo-g-half-open")
        expectWholeBar()
        expectTerminal("$ echo a line kept whole")

        XCUIDevice.shared.orientation = .portrait
        fold(0, "duo-h-closed-again")
        expectWholeBar()
        expectTerminal("$ echo a line kept whole")
        expectCount(0, of: unfocusedPanes)
        fold(.pi, "duo-i-open-again")
        expectCount(1, of: unfocusedPanes)
        expectTerminal("$ echo a line kept whole")
        type("\n")
        expectTerminal("\na line kept whole")
    }

    func testOnlyAnOpenDuoOpensWindows() {
        launchPractice()
        run("echo original-window")
        expectTerminal("\noriginal-window")
        tap(app.buttons["more"])
        XCTAssertTrue(app.buttons["Clear"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["New Window"].exists)
        tap(app.buttons["Clear"])
        fold(.pi, "duo-one-window")
        tap(app.buttons["more"])
        tap(app.buttons["New Window"])
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
        settle()
        snapshot("duo-new-window")
    }
}
