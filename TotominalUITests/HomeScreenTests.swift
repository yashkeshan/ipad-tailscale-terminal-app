import XCTest

final class HomeScreenTests: AppTestCase {
    func testHomeScreenShowsTheIcon() {
        launch()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // Read in one go, since an icon that is still sliding in can be gone a moment later.
        func places() -> [CGRect] {
            guard let screen = try? springboard.snapshot() else { return [] }
            var found: [CGRect] = []
            var waiting: [any XCUIElementSnapshot] = [screen]
            while let next = waiting.popLast() {
                if next.elementType == .icon, next.identifier == "Totominal",
                   !next.frame.isEmpty, screen.frame.contains(next.frame) {
                    found.append(next.frame)
                }
                waiting += next.children
            }
            return found
        }
        func appears() -> Bool {
            let deadline = Date().addingTimeInterval(8)
            var before: [CGRect] = []
            repeat {
                let now = places()
                // Still in the same place, so it has stopped moving.
                if now.contains(where: before.contains) { return true }
                before = now
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            } while Date() < deadline
            return false
        }
        var found = appears()
        for _ in 0..<4 where !found {
            springboard.swipeLeft()
            found = appears()
        }
        XCTAssertTrue(found, "no icon on the Home Screen")
        snapshot("home-screen-icon")
    }
}
