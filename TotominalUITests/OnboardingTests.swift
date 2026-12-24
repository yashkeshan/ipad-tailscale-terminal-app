import XCTest

/// The guided setup. Addresses end in `.invalid`, which never resolves, so nothing is reached.
final class OnboardingTests: AppTestCase {
    private func firstRun(_ arguments: [String] = []) {
        launch(arguments, skipOnboarding: false)
        XCTAssertTrue(app.buttons["onboarding-practice"].waitForExistence(timeout: 20))
    }

    func testJustLookAroundOpensThePracticeShell() {
        firstRun()
        snapshot("setup-welcome")
        tap(app.buttons["onboarding-practice"])
        expectTerminal("guest@practice")
    }

    func testTheTermsCanBeReadBeforeStarting() {
        firstRun()
        tap(app.links["Terms of Use"].firstMatch)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Suggestions can be wrong"))
            .firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["legal-done"])
        tap(app.links["Privacy Policy"].firstMatch)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "No data collected"))
            .firstMatch.waitForExistence(timeout: 10))
        tap(app.buttons["legal-done"])
        XCTAssertTrue(app.buttons["onboarding-setup"].isHittable)
    }

    func testReturnGoesToTheNextField() {
        firstRun()
        tap(app.buttons["onboarding-setup"])
        tap(app.buttons["setup-workstation"])
        tap(app.buttons["setup-continue"])
        tap(app.buttons["setup-continue"])
        fill("setup-address", with: "spark.invalid\n")
        app.typeText("me\n")
        app.typeText("Spark\n")
        snapshot("setup-filled")
        for (field, text) in [("setup-address", "spark.invalid"), ("setup-user", "me"), ("setup-name", "Spark")] {
            XCTAssertEqual(element(field).value as? String, text)
        }
    }

    func testReturnGoesThroughTheComputerForm() {
        launch()
        tap(app.buttons["start-add-host"])
        tap(app.buttons["setup-manual"])
        fill("host-name", with: "Spark\n")
        for text in ["spark.invalid\n", "\n", "me\n", "not-a-real-password"] { app.typeText(text) }
        for (field, text) in [("host-name", "Spark"), ("host-address", "spark.invalid"), ("host-user", "me")] {
            XCTAssertEqual(element(field).value as? String, text)
        }
        XCTAssertNotEqual(element("host-password").value as? String, "Password")
        snapshot("form-filled")
    }

    func testSkipAddsNothing() {
        firstRun()
        tap(app.buttons["onboarding-done"])
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "start-host-")).count, 0)
    }

    func testAMacIsSetUpStepByStep() {
        firstRun()
        tap(app.buttons["onboarding-setup"])
        let next = app.buttons["setup-continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 10))
        XCTAssertFalse(next.isEnabled, "nothing is chosen yet")
        tap(app.buttons["setup-mac"])
        snapshot("setup-what")
        tap(next)
        // The instructions have a step to themselves, so nobody can miss them.
        XCTAssertTrue(app.staticTexts["Turn on SSH"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["Turn on Remote Login."].isHittable)
        snapshot("setup-turn-on")
        tap(app.buttons["setup-continue"])
        XCTAssertTrue(element("setup-address").waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["setup-continue"].isEnabled)
        fill("setup-address", with: "studio.invalid")
        fill("setup-user", with: "me")
        snapshot("setup-where")
        tap(app.buttons["setup-continue"])
        fill("setup-password", with: "not-a-real-password")
        XCTAssertTrue(app.buttons["onboarding-done"].exists, "Skip is always there")
        tap(app.buttons["setup-connect"])
        // The computer is named after its address and opened in a tab.
        XCTAssertTrue(app.buttons["tab-0"].waitForExistence(timeout: 30))
        showComputers()
        XCTAssertTrue(app.buttons["host-studio"].waitForExistence(timeout: 20))
    }

    func testAKeyCanBeMadeAndBackGoesBack() {
        firstRun()
        tap(app.buttons["onboarding-setup"])
        tap(app.buttons["setup-workstation"])
        tap(app.buttons["setup-continue"])
        let copy = app.buttons.matching(identifier: "setup-copy").firstMatch
        tap(copy)
        wait(for: copy, "label == %@", "Copied")
        tap(app.buttons["setup-continue"])
        fill("setup-address", with: "spark.invalid")
        fill("setup-user", with: "me")
        tap(app.buttons["setup-continue"])
        let connect = app.buttons["setup-connect"]
        XCTAssertTrue(connect.waitForExistence(timeout: 10))
        XCTAssertFalse(connect.isEnabled, "no key yet")
        tap(app.buttons["setup-create-key"])
        XCTAssertTrue(app.buttons.matching(identifier: "setup-copy").firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(connect.isEnabled)
        snapshot("setup-key")
        tap(app.buttons["setup-back"])
        XCTAssertTrue(element("setup-address").waitForExistence(timeout: 10))
    }

    func testTheDetailsCanBeEnteredWithoutTheGuide() {
        firstRun()
        tap(app.buttons["onboarding-setup"])
        tap(app.buttons["setup-manual"])
        XCTAssertTrue(element("host-address").waitForExistence(timeout: 10))
        tap(app.buttons["Cancel"])
        XCTAssertTrue(app.buttons["open-practice"].waitForExistence(timeout: 20))
    }

    func testAComputerCanBeAddedFromEverywhere() {
        launch()
        // The start page, then the sidebar, Settings and Help.
        tap(app.buttons["start-add-host"])
        XCTAssertTrue(app.buttons["setup-mac"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["setup-back"].exists, "there is no welcome to go back to")
        tap(app.buttons["onboarding-done"])
        openSettings()
        tap(app.buttons["settings-guided-setup"])
        XCTAssertTrue(app.buttons["setup-mac"].waitForExistence(timeout: 10))
        tap(app.buttons["onboarding-done"])
        showComputers()
        tap(app.buttons["add-host"])
        XCTAssertTrue(app.buttons["setup-mac"].waitForExistence(timeout: 10))
        tap(app.buttons["onboarding-done"])
        tap(app.buttons["sidebar-practice"])
        expectTerminal("guest@practice")
        if isNarrow {
            tap(app.buttons["more"])
            tap(app.buttons["Help"])
        } else {
            tap(app.buttons["sidebar-help"])
        }
        tap(app.buttons["help-guided-setup"])
        XCTAssertTrue(app.buttons["setup-mac"].waitForExistence(timeout: 10))
    }
}
