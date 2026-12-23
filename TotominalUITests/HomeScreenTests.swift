import XCTest

final class HomeScreenTests: AppTestCase {
    func testHomeScreenShowsTheIcon() {
        launch()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // An iPad can show the icon twice, on a page and among the Dock's recent apps.
        let icons = springboard.icons.matching(identifier: "Totominal")
        func appears() -> Bool {
            let deadline = Date().addingTimeInterval(8)
            repeat {
                // One that is still sliding in has no point to tap, and asking is an error.
                let onScreen = icons.allElementsBoundByIndex.filter {
                    $0.exists && springboard.frame.contains($0.frame) && !$0.frame.isEmpty
                }
                if onScreen.contains(where: \.isHittable) { return true }
                RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            } while Date() < deadline
            return false
        }
        var found = appears()
        for _ in 0..<4 where !found {
            springboard.swipeLeft()
            found = appears()
        }
        XCTAssertTrue(found, "no hittable icon; \(icons.count) matches")
        snapshot("home-screen-icon")
    }
}
