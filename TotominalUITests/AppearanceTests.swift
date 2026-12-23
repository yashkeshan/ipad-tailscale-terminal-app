import XCTest

final class AppearanceTests: AppTestCase {
    private func openSettings() {
        tap(app.buttons["more"])
        tap(app.buttons["App Settings"])
    }

    func testChoosingAThemeRecoloursTheTerminal() {
        launchPractice()
        openSettings()
        tap(app.switches["match-system"].switches.firstMatch)
        tap(element("theme"))
        snapshot("theme-gallery")
        let dracula = app.buttons["theme-dracula"]
        scrollTo(dracula)
        tap(dracula)
        XCTAssertTrue(dracula.isSelected)
        app.navigationBars.buttons.firstMatch.tap()
        tap(app.buttons["settings-done"])
        expectBackground(0x282A36)
        terminal.tap()
        run("colors")
        expectTerminal("colour 36")
        snapshot("theme-dracula")
    }

    func testAThemeColoursSettingsAndTheHostList() {
        launch(["-ui-test-light"])
        openSettings()
        tap(app.switches["match-system"].switches.firstMatch)
        tap(element("theme"))
        let dracula = app.buttons["theme-dracula"]
        scrollTo(dracula)
        tap(dracula)
        app.navigationBars.buttons.firstMatch.tap()
        expectPageColour(0x282A36, not: 0xFBF4E7, of: "settings-form", share: 0.1)
        snapshot("theme-settings")
        tap(app.buttons["settings-done"])
        // On a phone the host list is behind the back button.
        if isPhone { tap(app.navigationBars.buttons.firstMatch) }
        // An iPad's sidebar has the shade of a card, to stand apart from the terminal.
        expectPageColour(isPhone ? 0x282A36 : 0x373843, not: 0xFBF4E7, of: "host-list", share: 0.15)
        snapshot("theme-host-list")
    }

    /// The colours are those of the two Totominal themes at full warmth.
    func testEveningColoursWarmTheWholeApp() {
        for (mode, base, warm) in [("light", 0xFBF4E7, 0xF6E7D1), ("dark", 0x122231, 0x221A15)] {
            launchPractice(["-ui-test-\(mode)", "-ui-test-warmth", "1"])
            expectBackground(warm)
            snapshot("evening-\(mode)")
            openSettings()
            expectPageColour(warm, not: base, of: "settings-form", share: 0.1)
            snapshot("evening-settings-\(mode)")
        }
    }

    func testLargeTextKeepsControlsUsable() {
        launchPractice(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        snapshot("large-text-terminal")
        openSettings()
        XCTAssertTrue(app.buttons["settings-done"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["settings-done"].isHittable)
        snapshot("large-text-settings")
    }

    func testTextSizeShortcutsWork() throws {
        try XCTSkipIf(isPhone, "uses the Command-plus shortcut")
        launchPractice()
        primeHardwareKeyboard()
        for _ in 0..<8 { app.typeKey("+", modifierFlags: .command) }
        run("echo bigger")
        expectTerminal("\nbigger")
        snapshot("bigger-text")
        openSettings()
        XCTAssertTrue(app.staticTexts["Text size: 22"].waitForExistence(timeout: 10))
        tap(app.buttons["settings-done"])
        terminal.tap()
        primeHardwareKeyboard()
        app.typeKey("0", modifierFlags: .command)
        openSettings()
        XCTAssertTrue(app.staticTexts["Text size: 14"].waitForExistence(timeout: 10))
    }

    func testOnboardingPrivacyAndAbout() {
        launch(skipOnboarding: false)
        XCTAssertTrue(app.buttons["onboarding-practice"].waitForExistence(timeout: 20))
        snapshot("onboarding")
        tap(app.buttons["onboarding-practice"])
        expectTerminal("guest@practice")
        openSettings()
        let privacy = element("privacy-link")
        scrollTo(privacy)
        tap(privacy)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "No data collected"))
            .firstMatch.waitForExistence(timeout: 10))
        snapshot("privacy")
        app.navigationBars.buttons.firstMatch.tap()
        let terms = element("terms-link")
        scrollTo(terms)
        tap(terms)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Suggestions can be wrong"))
            .firstMatch.waitForExistence(timeout: 10))
        snapshot("terms")
        app.navigationBars.buttons.firstMatch.tap()
        let acknowledgements = element("acknowledgements-link")
        scrollTo(acknowledgements)
        tap(acknowledgements)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Miguel de Icaza"))
            .firstMatch.waitForExistence(timeout: 10))
        app.navigationBars.buttons.firstMatch.tap()
        let about = element("about-link")
        scrollTo(about)
        tap(about)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Version 1.0"))
            .firstMatch.waitForExistence(timeout: 10))
        snapshot("about")
    }
}
