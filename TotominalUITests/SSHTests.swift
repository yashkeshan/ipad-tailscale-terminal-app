import XCTest

/// Real SSH from the app to throwaway servers on the machine running the simulator.
/// Commands sent: echo, stty, cat, exit.
final class SSHTests: AppTestCase {
    private var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// CI sets `TOTOMINAL_REQUIRE_SERVERS=1`, so there a missing server is a failure.
    private func setting(_ name: String) throws -> String {
        let value = environment[name].flatMap { $0.isEmpty ? nil : $0 }
        if value == nil && environment["TOTOMINAL_REQUIRE_SERVERS"] != "1" {
            throw XCTSkip("SSH test servers aren't running: \(name) is not set")
        }
        return try XCTUnwrap(value, "\(name) is not set")
    }

    private func openHostForm() {
        tap(app.buttons["start-add-host"])
    }

    private func fillHost(name: String, port: String, user: String) {
        fill("host-name", with: name)
        fill("host-address", with: "127.0.0.1")
        fill("host-port", with: port)
        fill("host-user", with: user)
    }

    /// Makes a key in the app and returns its public half.
    private func generateKey(_ name: String) -> String {
        tap(app.buttons["Key"])
        tap(element("manage-keys"))
        fill("key-name", with: name)
        tap(app.buttons["generate-key"])
        tap(element("key-row-\(name)"))
        let publicKey = element("public-key")
        XCTAssertTrue(publicKey.waitForExistence(timeout: 20))
        let line = publicKey.label
        snapshot("key-detail")
        app.navigationBars.buttons.firstMatch.tap()
        app.navigationBars.buttons.firstMatch.tap()
        tap(element("host-key-picker"))
        tap(app.buttons[name])
        return line
    }

    private func authorize(_ publicKey: String) throws {
        XCTAssertTrue(publicKey.hasPrefix("ssh-ed25519 "))
        let url = URL(fileURLWithPath: try setting("TOTOMINAL_SSHD_DIR")).appendingPathComponent("authorized_keys")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((publicKey + "\n").utf8))
        try handle.close()
    }

    private func saveAndOpen(_ name: String) {
        tap(app.buttons["save-host"])
        // A tap while the form is still sliding away is lost.
        XCTAssertTrue(app.buttons["save-host"].waitForNonExistence(timeout: 10))
        tap(app.buttons["start-host-\(name)"])
    }

    private func trustHost() {
        XCTAssertTrue(element("host-fingerprint").waitForExistence(timeout: 30))
        XCTAssertTrue(element("host-fingerprint").label.contains("SHA256:"))
        snapshot("host-key-question")
        tap(app.buttons["trust-host"])
    }

    /// Types a command whose output differs from what was typed, and waits for it.
    private func expectShell(_ tag: String) {
        run("echo \(tag)-$((40+2))")
        expectTerminal("\(tag)-42", timeout: 30)
    }

    private func sizes(in text: String) -> [String] {
        text.split(separator: "\n").map(String.init).filter { line in
            let parts = line.split(separator: " ")
            return parts.count == 2 && parts.allSatisfy { Int($0) != nil }
        }
    }

    func testKeySignInParallelSessionsAndRemoteCompletion() throws {
        let port = try setting("TOTOMINAL_SSHD_PORT")
        let user = try setting("TOTOMINAL_SSHD_USER")
        let folder = URL(fileURLWithPath: try setting("TOTOMINAL_SSHD_DIR")).appendingPathComponent("files")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("seen-by-cat\n".utf8).write(to: folder.appendingPathComponent("spinner notes.txt"))

        launch()
        openHostForm()
        fillHost(name: "box", port: port, user: user)
        try authorize(generateKey("uikey"))
        saveAndOpen("box")
        trustHost()
        terminal.tap()
        expectShell("first")
        snapshot("ssh-session")

        // With the kitty keyboard protocol on, Command shortcuts must still reach the app.
        if !isPhone {
            run("printf '\\033[>1u'; echo kitty-$((1+1))")
            expectTerminal("kitty-2", timeout: 30)
            primeHardwareKeyboard()
            app.typeKey("t", modifierFlags: .command)
            XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 20))
            app.typeKey("w", modifierFlags: [.command, .option])
            terminal.tap()
            run("printf '\\033[<u'; echo kitty-$((2+2))")
            expectTerminal("kitty-4", timeout: 30)
        }

        // Completion of files on the server.
        type("cat \(folder.path)/spin")
        expectGhost("ner\\ notes.txt")
        tap(app.buttons["suggestion-spinner notes.txt"])
        type("\n")
        expectTerminal("seen-by-cat", timeout: 30)

        // The terminal size reaches the server, also after it changes.
        run("stty size; echo sized-$((1+1))")
        expectTerminal("sized-2", timeout: 30)
        let before = sizes(in: transcript.label).last
        XCUIDevice.shared.orientation = isPhone ? .landscapeLeft : .portrait
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        terminal.tap()
        run("stty size; echo turned-$((1+1))")
        expectTerminal("turned-2", timeout: 30)
        XCTAssertNotNil(before)
        XCTAssertNotEqual(before, sizes(in: transcript.label).last, "the size should change on rotation")
        XCUIDevice.shared.orientation = isPhone ? .portrait : .landscapeLeft
        terminal.tap()

        // A second session to the same computer, at the same time.
        tap(element("new-tab"))
        tap(app.buttons["Connect to box"])
        XCTAssertTrue(app.buttons["tab-1"].waitForExistence(timeout: 20))
        terminal.tap()
        expectShell("second")
        expectNotInTerminal("first-42")
        tap(app.buttons["tab-0"])
        expectTerminal("turned-2")
        terminal.tap()
        expectShell("still")

        run("exit")
        wait(for: element("connection-title"), "label CONTAINS %@", "shell ended", timeout: 30)
        tap(app.buttons["reconnect"])
        terminal.tap()
        expectShell("again")
    }

    func testPasswordSignIn() throws {
        launch(["-ui-test-still"])
        openHostForm()
        fillHost(name: "pw", port: try setting("TOTOMINAL_PASSWORD_PORT"), user: "tester")
        saveAndOpen("pw")
        fill("password-field", with: "wrong-\(UUID().uuidString.prefix(6))")
        tap(app.buttons["password-connect"])
        trustHost()
        wait(for: element("connection-title"), "label CONTAINS %@", "rejected", timeout: 30)
        snapshot("sign-in-rejected")
        tap(app.buttons["reconnect"])
        fill("password-field", with: try setting("TOTOMINAL_PASSWORD"))
        tap(app.buttons["password-connect"])
        expectTerminal("password sign-in ok", timeout: 30)
    }

    func testSavedPasswordAndTrustSurviveRelaunch() throws {
        let state = ["TOTOMINAL_TEST_STATE": UUID().uuidString]
        let port = try setting("TOTOMINAL_PASSWORD_PORT")
        let password = try setting("TOTOMINAL_PASSWORD")
        launch(["-ui-test-still"], environment: state)
        openHostForm()
        fillHost(name: "keeper", port: port, user: "tester")
        saveAndOpen("keeper")
        fill("password-field", with: password)
        tap(app.switches["save-password"].switches.firstMatch)
        tap(app.buttons["password-connect"])
        trustHost()
        expectTerminal("password sign-in ok", timeout: 30)

        // The tab comes back and waits. Connecting asks nothing.
        app.terminate()
        launch(environment: state)
        tap(app.buttons["reconnect"], timeout: 30)
        expectTerminal("password sign-in ok", timeout: 30)
        XCTAssertFalse(element("password-field").exists)
        XCTAssertFalse(element("host-fingerprint").exists)

        tap(app.buttons["more"])
        tap(app.buttons["App Settings"])
        let toggle = app.switches["reconnect-toggle"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        tap(toggle.switches.firstMatch)
        tap(app.buttons["settings-done"])

        app.terminate()
        launch(environment: state)
        expectTerminal("password sign-in ok", timeout: 30)
        XCTAssertFalse(app.buttons["reconnect"].exists)
        snapshot("reconnected-on-opening")
    }

    func testTailscaleStyleSignInShowsTheBannerLink() throws {
        let port = try setting("TOTOMINAL_NONE_PORT")
        launch()
        openHostForm()
        fillHost(name: "tail", port: port, user: "tester")
        tap(app.buttons["Tailscale SSH"])
        saveAndOpen("tail")
        trustHost()
        XCTAssertTrue(element("banner-link").waitForExistence(timeout: 30))
        snapshot("sign-in-banner")
        expectTerminal("it worked", timeout: 30)
    }

    func testChangedHostKeyIsBlockedUntilReplaced() throws {
        let port = try setting("TOTOMINAL_SSHD_PORT")
        launch(environment: ["TOTOMINAL_TEST_STALE_HOST_PORT": port])
        openHostForm()
        fillHost(name: "moved", port: port, user: try setting("TOTOMINAL_SSHD_USER"))
        try authorize(generateKey("movedkey"))
        saveAndOpen("moved")
        wait(for: element("connection-title"), "label CONTAINS %@", "key has changed", timeout: 30)
        XCTAssertTrue(element("changed-fingerprints").exists)
        XCTAssertFalse(app.buttons["trust-host"].exists)
        snapshot("changed-host-key")
        tap(app.buttons["replace-key"])
        tap(app.buttons["Replace Key"])
        trustHost()
        terminal.tap()
        expectShell("replaced")
    }

    func testRefusedConnectionExplainsItself() {
        launch()
        openHostForm()
        fillHost(name: "closed", port: "1", user: "tester")
        tap(app.buttons["Tailscale SSH"])
        saveAndOpen("closed")
        wait(for: element("connection-title"), "label CONTAINS %@", "refused", timeout: 30)
        snapshot("connection-refused")
    }

    func testImportExplainsAnUnusableKey() {
        launch()
        openHostForm()
        tap(app.buttons["Key"])
        tap(element("manage-keys"))
        tap(app.buttons["show-import"])
        fill("import-text", with: "ssh-ed25519 AAAA example")
        tap(app.buttons["import-key"])
        wait(for: element("import-error"), "label CONTAINS %@", "public key")
    }
}
