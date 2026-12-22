import XCTest

final class HomeScreenTests: AppTestCase {
    func testHomeScreenShowsTheIcon() {
        launch()
        XCUIDevice.shared.press(.home)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let icon = springboard.icons["Totominal"]
        // A new app can land on a later page.
        for _ in 0..<5 where !(icon.exists && icon.isHittable) {
            springboard.swipeLeft()
        }
        XCTAssertTrue(icon.waitForExistence(timeout: 10))
        XCTAssertTrue(icon.isHittable)
        snapshot("home-screen-icon")
    }
}
