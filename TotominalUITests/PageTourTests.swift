import XCTest

/// Opens every page of the app once and keeps a picture of each, to look at the design as a
/// whole. It also fails if a page can't be reached.
final class PageTourTests: AppTestCase {
    /// Opens a row of the page on screen, takes the picture and comes back.
    private func visit(_ row: String, _ name: String, scrolls: Bool = false) {
        let link = element(row)
        scrollTo(link)
        tap(link)
        settle()
        snapshot(name)
        if scrolls {
            app.swipeUp()
            settle()
            snapshot(name + "-lower")
        }
        goBack()
    }

    private func settle() { RunLoop.current.run(until: Date().addingTimeInterval(0.8)) }

    private func tourOfSettings(_ look: String) {
        launch(["-ui-test-\(look)", "-ui-test-sample-hosts"])
        openSettings()
        settle()
        snapshot("\(look)-settings")
        visit("appearance-link", "\(look)-appearance", scrolls: true)
        visit("terminal-link", "\(look)-terminal")
        visit("suggestions-link", "\(look)-suggestions")
        visit("assistant-link", "\(look)-assistant-settings")
        visit("siri-link", "\(look)-siri")
        visit("keys-link", "\(look)-keys-empty")
        visit("known-hosts", "\(look)-trusted")
        visit("safety-link", "\(look)-safety")
        app.swipeUp()
        settle()
        snapshot("\(look)-settings-lower")
        visit("shortcuts-link", "\(look)-shortcuts")
        visit("privacy-link", "\(look)-privacy", scrolls: true)
        visit("terms-link", "\(look)-terms")
        tap(element("about-link"))
        settle()
        snapshot("\(look)-about")
        scrollTo(element("acknowledgements-link"))
        tap(element("acknowledgements-link"))
        settle()
        snapshot("\(look)-acknowledgements")
        tap(element("licence-0"))
        settle()
        snapshot("\(look)-licence")
    }

    func testSettingsByDay() { tourOfSettings("light") }

    func testSettingsAtNight() { tourOfSettings("dark") }

    func testHelp() {
        launch(["-ui-test-light"])
        openSettings("help-link")
        settle()
        snapshot("help")
        visit("help-Connect to a computer", "help-connect")
        visit("help-Suggestions", "help-suggestions")
        visit("help-AI tools on your computers", "help-tools")
        visit("help-File suggestions on a Mac", "help-files")
    }

    func testStartKeysAndForm() {
        launch(["-ui-test-light"])
        XCTAssertTrue(app.buttons["start-add-host"].waitForExistence(timeout: 20))
        settle()
        snapshot("start-empty")
        tap(app.buttons["more"])
        settle()
        snapshot("more-menu")
        tap(app.buttons["App Settings"])
        tap(app.buttons["settings-done"])
        if isNarrow {
            goBack()
            settle()
            snapshot("sidebar-empty")
            tap(app.buttons["add-host"])
            tap(app.buttons["setup-manual"])
        } else {
            openComputerForm()
        }
        settle()
        snapshot("form")
        tap(app.buttons["Key"])
        tap(element("manage-keys"))
        createAndOpenKey("my-ipad")
        settle()
        snapshot("key-detail")
        goBack()
        settle()
        snapshot("keys")
        scrollTo(app.buttons["show-import"])
        tap(app.buttons["show-import"])
        settle()
        snapshot("key-import")
    }

    func testStartWithComputersAndAssistant() {
        launch(["-ui-test-dark", "-ui-test-sample-hosts"])
        XCTAssertTrue(app.buttons["start-add-host"].waitForExistence(timeout: 20))
        settle()
        snapshot("start-computers")
        if isNarrow {
            goBack()
            settle()
            snapshot("sidebar-computers")
            tap(app.buttons["sidebar-practice"])
        } else {
            tap(app.buttons["open-practice"])
        }
        expectTerminal("guest@practice")
        tap(app.buttons["bar-assistant"])
        // The practice shell has Ollama, so the assistant lists it once the lookup is back.
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "ollama"))
            .firstMatch.waitForExistence(timeout: 10))
        settle()
        snapshot("assistant")
    }

    func testSetup() {
        launch(["-ui-test-light"], skipOnboarding: false)
        XCTAssertTrue(app.buttons["onboarding-setup"].waitForExistence(timeout: 20))
        settle()
        snapshot("setup-1")
        tap(app.buttons["onboarding-setup"])
        tap(app.buttons["setup-workstation"])
        settle()
        snapshot("setup-2")
        tap(app.buttons["setup-continue"])
        settle()
        snapshot("setup-3")
        tap(app.buttons["setup-continue"])
        settle()
        snapshot("setup-4")
        fill("setup-address", with: "spark.invalid")
        fill("setup-user", with: "me")
        tap(app.buttons["setup-continue"])
        settle()
        snapshot("setup-5")
        tap(app.buttons["setup-create-key"])
        settle()
        snapshot("setup-6")
    }
}
