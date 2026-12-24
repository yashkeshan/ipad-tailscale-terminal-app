import Testing
@testable import TotominalKit

/// The whole loop: practice shell, emulator, tracker, completion and session.
@MainActor
struct Rig {
    let surface: HeadlessSurface
    let session: SessionController
    let history = HistoryStore()

    init(cols: Int = 80) async {
        surface = HeadlessSurface(cols: cols)
        session = SessionController(historyKey: "practice", history: history) { _ in PracticeTransport() }
        session.surface = surface
        surface.controller = session
        session.connect()
        await waitForPrompt()
    }

    func waitForPrompt() async {
        await eventually("prompt") { surface.text.split(separator: "\n").last?.hasSuffix("$") == true }
    }

    func type(_ text: String) async {
        for character in text {
            let revision = session.outputRevision
            session.send(Array(String(character).utf8))
            await eventually("echo") { session.outputRevision != revision }
        }
    }

    func enter() async {
        let revision = session.outputRevision
        session.send([0x0D])
        await eventually("output") { session.outputRevision != revision }
    }

    var lastLine: String {
        String(surface.text.split(separator: "\n").last ?? "")
    }

    var commands: [String] { history.entries(host: "practice").map(\.command).sorted() }
}

@MainActor
@Suite struct SessionTests {
    @Test func connectsAndRunsCommands() async {
        let rig = await Rig()
        #expect(rig.session.state == .connected)
        await rig.type("echo spin")
        await rig.enter()
        await rig.waitForPrompt()
        #expect(rig.surface.text.contains("\nspin\n"))
        await eventually("history") { rig.commands == ["echo spin"] }
    }

    /// Everything the user sends brings a scrolled view back to the prompt, but the emulator's
    /// answers to the program don't.
    @Test func reportsInputFromTheUserOnly() async {
        let rig = await Rig()
        var count = 0
        rig.session.onUserInput = { count += 1 }
        rig.session.send(Array("\u{1b}[1;1R".utf8))
        #expect(count == 0)
        rig.session.send(Array("\u{1b}[A".utf8))
        #expect(count == 1)
        await rig.type("git stat")
        #expect(rig.session.acceptGhost())
        #expect(count == 10)
    }

    /// A shell draws its line again after a new width, and what was typed stays known.
    @Test(arguments: [30, 60, 120]) func keepsTheLineWhenTheWidthChanges(columns: Int) async {
        let rig = await Rig()
        await rig.type("echo a line that is longer than the prompt")
        let revision = rig.session.outputRevision
        rig.surface.resize(columns: columns)
        rig.session.resize(rig.surface.size)
        await eventually("redrawn") { rig.session.outputRevision != revision }
        #expect(rig.surface.joined.contains("guest@practice:~$ echo a line that is longer than the prompt"))
        #expect(rig.surface.joined.components(separatedBy: "guest@practice").count == 2)
        #expect(rig.session.currentText == "echo a line that is longer than the prompt")
        await rig.enter()
        await eventually("history") { rig.commands == ["echo a line that is longer than the prompt"] }
    }

    @Test func offersAndAcceptsACompletionWithoutRunningIt() async {
        let rig = await Rig()
        await rig.type("git stat")
        #expect(rig.session.ghost == "us")
        #expect(rig.session.acceptGhost())
        await eventually("accepted") { rig.lastLine.hasSuffix("$ git status") }
        #expect(!rig.surface.text.contains("On branch"), "accepting must not press Return")
    }

    @Test func completesRemotePathsThroughProbes() async {
        let rig = await Rig()
        await rig.type("cat REA")
        await eventually("path suggestion") { rig.session.ghost == "DME.txt" }
        #expect(rig.session.acceptGhost())
        await eventually("accepted") { rig.lastLine.hasSuffix("cat README.txt") }
    }

    @Test func followsTheWorkingDirectory() async {
        let rig = await Rig()
        await rig.type("cd projects/spinner")
        await rig.enter()
        await rig.waitForPrompt()
        await rig.type("cat ma")
        await eventually("relative path") { rig.session.completions.suggestions.contains { $0.title == "main.py" } }
        await rig.enter()
        await rig.waitForPrompt()
        await rig.type("git switch fea")
        await eventually("branch") { rig.session.ghost == "ture/smooth-spin" }
    }

    @Test func tappingAFuzzyChipReplacesTheWord() async {
        let rig = await Rig()
        await rig.type("git stts")
        await eventually("chip") { rig.session.completions.suggestions.contains { $0.title == "status" } }
        let chip = rig.session.completions.suggestions.first { $0.title == "status" }!
        #expect(rig.session.accept(chip))
        await eventually("replaced") { rig.lastLine.hasSuffix("$ git status") }
    }

    @Test func staleSuggestionsCannotBeAccepted() async {
        let rig = await Rig()
        await rig.type("git sta")
        await eventually("chip") { !rig.session.completions.suggestions.isEmpty }
        let chip = rig.session.completions.suggestions.first!
        await rig.type("x")
        #expect(!rig.session.accept(chip))
    }

    @Test func passwordInputIsNeverSuggestedOrStored() async {
        let rig = await Rig()
        await rig.type("password-demo")
        await rig.enter()
        await eventually("prompt") { rig.surface.text.contains("not shown") }
        rig.session.send(Array("opensesame".utf8))
        try? await Task.sleep(for: .milliseconds(100))
        #expect(rig.session.completions == .empty)
        await rig.enter()
        await rig.waitForPrompt()
        #expect(!rig.surface.text.contains("opensesame"))
        #expect(rig.commands == ["password-demo"])
    }

    @Test func chatInputIsNotStoredAsCommands() async {
        let rig = await Rig()
        await rig.type("ollama run llama3.2")
        await rig.enter()
        await eventually("chat") { rig.lastLine.hasPrefix(">>>") }
        await rig.type("hello there")
        #expect(rig.session.completions == .empty)
        await rig.enter()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(rig.commands == ["ollama run llama3.2"])
    }

    @Test func fullScreenProgramPausesSuggestions() async {
        let rig = await Rig()
        await rig.type("top")
        await rig.enter()
        await eventually("top") { rig.surface.screen.isAlternate }
        let revision = rig.session.outputRevision
        rig.session.send(Array("q".utf8))
        await eventually("back") { rig.session.outputRevision != revision && !rig.surface.screen.isAlternate }
        await rig.type("git stat")
        #expect(rig.session.ghost == "us")
    }

    @Test func sessionsAreIndependent() async {
        let one = await Rig()
        let two = await Rig()
        await one.type("cd projects")
        await one.enter()
        await one.waitForPrompt()
        await two.type("pwd")
        await two.enter()
        await two.waitForPrompt()
        #expect(two.surface.text.contains("/home/guest\n"))
        #expect(!two.surface.text.contains("cd projects"))
    }

    @Test func exitThenReconnectKeepsScrollback() async {
        let rig = await Rig()
        await rig.type("echo keepme")
        await rig.enter()
        await rig.waitForPrompt()
        await rig.type("exit")
        rig.session.send([0x0D])
        await eventually("exit") { rig.session.state == .disconnected(.exited(status: 0)) }
        rig.session.send(Array("ignored".utf8))
        rig.session.connect()
        await eventually("reconnect") { rig.session.state == .connected }
        await rig.waitForPrompt()
        #expect(rig.surface.text.contains("keepme"))
        rig.session.disconnect()
        #expect(rig.session.state == .disconnected(.closedByUser))
    }
}
