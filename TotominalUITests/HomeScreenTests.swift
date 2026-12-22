import XCTest

final class HomeScreenTests: AppTestCase {
    func testHomeScreenShowsTheIcon() {
        launch()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Totominal"]
        // A new app can land on a later page. The icon isn't hittable while Home is
        // still animating in, so wait before moving on.
        func appears() -> Bool {
            let ready = XCTNSPredicateExpectation(
                predicate: NSPredicate(format: "exists == true AND hittable == true"), object: icon)
            return XCTWaiter.wait(for: [ready], timeout: 8) == .completed
        }
        var found = appears()
        for _ in 0..<4 where !found {
            springboard.swipeLeft()
            found = appears()
        }
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        XCTAssertTrue(icon.isHittable)
        snapshot("home-screen-icon")
    }
}
