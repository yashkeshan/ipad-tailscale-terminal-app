import Foundation
import Testing
@testable import TotominalKit

private let now = Date()

private func entry(
    _ command: String, _ count: Int = 1, days: Double = 0, directories: [String: Int] = [:],
    after: [String: Int] = [:]
) -> HistoryEntry {
    HistoryEntry(
        command: command, count: count, lastUsed: now.addingTimeInterval(-days * 86_400),
        directories: directories, after: after)
}

private func temporaryFile() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("suggest-\(UUID().uuidString).json")
}

/// The strings here are text given to pure functions. None is ever executed.
@Suite struct RankingTests {
    let engine = CompletionEngine()

    func complete(
        _ line: String, _ history: [HistoryEntry] = [], cwd: String? = "~", listings: [String: [String]] = [:],
        names: [String] = [], previous: String? = nil, blocked: Set<String> = []
    ) -> Completions {
        engine.complete(
            line: line, history: history,
            context: RemoteContext(workingDirectory: cwd, listings: listings, commandNames: names),
            previous: previous, blocked: blocked, now: now)
    }

    func predict(
        after previous: String, _ history: [HistoryEntry] = [], cwd: String? = "~",
        listings: [String: [String]] = [:], blocked: Set<String> = []
    ) -> Completions {
        engine.predict(
            after: previous, history: history, context: RemoteContext(workingDirectory: cwd, listings: listings),
            blocked: blocked, now: now)
    }

    @Test func theBarHoldsThree() {
        #expect(CompletionEngine.limit == 3)
        #expect(complete("git ").suggestions.map(\.title) == ["status", "add", "commit"])
    }

    @Test func whatFollowsThePreviousCommandRanksHigher() {
        let history = [entry("make test", 4), entry("make run", 3, after: ["make build": 3])]
        #expect(complete("make ", history).suggestions.first?.title == "make test")
        let after = complete("make ", history, previous: "make build")
        #expect(after.suggestions.first?.title == "make run")
        #expect(after.suggestions.first?.detail == "Often next")
        #expect(after.ghost == "run")
    }

    @Test func theFolderCountsByItsShare() {
        let history = [
            entry("make deploy", 6, directories: ["/a": 1, "/b": 5]),
            entry("make docs", 4, directories: ["/a": 4]),
        ]
        #expect(complete("make d", history, cwd: "/b").suggestions.first?.title == "make deploy")
        let here = complete("make d", history, cwd: "/a")
        #expect(here.suggestions.first?.title == "make docs")
        #expect(here.suggestions.first?.detail == "Used here")
        #expect(complete("make d", history, cwd: "/c").suggestions.first?.detail == "Used 6 times")
    }

    @Test func aWordNeverOutranksALineUsedTwice() {
        #expect(complete("git ", [entry("git zz", 2, days: 4000)]).suggestions.first?.title == "git zz")
        // A slip made once ranks below the words.
        #expect(complete("git stat", [entry("git statsu")]).suggestions.first?.title == "status")
    }

    @Test func oneLetterGuessesAreNotShown() {
        #expect(complete("l", [entry("ls -la", 2)]).ghost == "")
        #expect(complete("l", [entry("ls -la", 3)]).ghost == "s -la")
        #expect(complete("g", names: ["x"]).ghost == "")
        #expect(complete("cat r", listings: ["~": ["readme"]]).ghost == "")
        #expect(complete("cat re", listings: ["~": ["readme"]]).ghost == "adme")
        #expect(complete("cat re", listings: ["~": ["readme", "recipe"]]).ghost == "")
        // Used once, but the only file that fits says the same.
        #expect(complete("cat re", [entry("cat readme", 1)], listings: ["~": ["readme"]]).ghost == "adme")
        #expect(complete("cat re", [entry("cat readme", 1)], listings: ["~": ["readme", "recipe"]]).ghost == "")
        #expect(complete("cat re", [entry("cat readme now", 1)], listings: ["~": ["readme"]]).ghost == "adme")
    }

    @Test func aLineUsedOnceIsDimmedOnlyWhereItWasUsed() {
        let history = [entry("zig build", directories: ["/p": 1])]
        #expect(complete("zig b", history, cwd: "/p", names: ["x"]).ghost == "uild")
        #expect(complete("zig b", history, cwd: "/q", names: ["x"]).ghost == "")
        #expect(complete("zig b", history, cwd: nil, names: ["x"]).ghost == "")
    }

    @Test func linesNamingSomethingThatIsNotThereAreDropped() {
        let history = [entry("cd old", 9), entry("cd src/lib", 9), entry("cd gone/away", 9), entry("cd src", 2)]
        let result = complete("cd ", history, cwd: "/w", listings: ["/w": ["src/"], "/w/src/": ["lib/"]])
        #expect(Set(result.suggestions.map(\.title)).isDisjoint(with: ["cd old", "cd gone/away"]))
        #expect(result.suggestions.map(\.title).contains("cd src/lib"))
        // Without the listing, or with an empty one that may be a failed probe, it stays.
        #expect(complete("cd ", history, cwd: "/w").suggestions.first?.title != nil)
        #expect(complete("cd o", history, cwd: "/w", listings: ["/w": []]).suggestions.first?.title == "cd old")
        // Option values are not file names, and writing commands may name new files.
        let other = [entry("tail -n 5 a.log", 2), entry("touch new", 2)]
        #expect(complete("t", other, listings: ["~": ["a.log"]]).suggestions.count >= 2)
    }

    @Test(arguments: [("gti", "git"), ("gti status", "git status"), ("dcoker ps", "docker ps"), ("pyhton3 x.py", "python3 x.py")])
    func typingSlipsAreOfferedInTheBar(line: String, fixed: String) {
        let result = complete(line, names: ["x"])
        let correction = result.suggestions.first { $0.kind == .correction }
        #expect(correction?.resultingLine == fixed)
        #expect(correction?.deleteCount == line.count)
        #expect(result.ghost == "")
    }

    @Test(arguments: ["gt", "git", "pyt", "export x", "zzzzz", "gti"])
    func noCorrectionWhenInDoubt(line: String) {
        // "gti" is real on this host.
        let names = line == "gti" ? ["gti"] : ["x"]
        #expect(!complete(line, names: names).suggestions.contains { $0.kind == .correction })
    }

    @Test func aWordRunTwiceIsNotASlip() {
        #expect(!complete("gti x", [entry("gti x y", 2)]).suggestions.contains { $0.kind == .correction })
    }

    @Test func slips() {
        for (typed, name) in [("gti", "git"), ("gi", "git"), ("gitt", "git"), ("got", "git")] {
            #expect(CompletionEngine.isOneSlip(typed, name), "\(typed)")
        }
        for (typed, name) in [("git", "git"), ("tig", "git"), ("g", "git"), ("gat", "git ")] {
            #expect(!CompletionEngine.isOneSlip(typed, name), "\(typed)")
        }
    }

    @Test func nextCommandComesFromHabitThenTheTable() {
        let history = [
            entry("git status", 9, after: ["git add .": 1]),
            entry("git commit -m wip", 2, after: ["git add .": 2]),
        ]
        let result = predict(after: "git add .", history)
        #expect(result.suggestions.map(\.title) == ["git commit -m wip", "git commit -m \""])
        #expect(result.suggestions.map(\.detail) == ["Often next", "Usual next step"])
        #expect(result.suggestions.map(\.kind) == [.history, .next])
        #expect(result.ghost == "", "two times is not enough to draw at the cursor")
        #expect(predict(after: "git add .", [entry("git commit -m wip", 3, after: ["git add .": 3])]).ghost == "git commit -m wip")
        #expect(predict(after: "git add -A").ghost == "", "the table is never drawn at the cursor")
        #expect(predict(after: "uptime").suggestions.isEmpty)
    }

    @Test(arguments: [
        ("git add .", "git commit -m \""), ("git commit -m 'a b'", "git push"),
        ("git clone https://github.com/a/tool.git", "cd tool"), ("git clone git@host:a/tool", "cd tool"),
        ("git clone --depth 1 https://x.test/a/tool/", "cd tool"), ("git clone ../up/tool there", "cd there"),
        ("mkdir -p 'My Stuff'", "cd My\\ Stuff"), ("mkdir ~/new", "cd ~/new"), ("ollama pull llama3.2:3b", "ollama run llama3.2:3b"),
        ("python3 -m venv .venv", "source .venv/bin/activate"), ("sudo apt update", "sudo apt upgrade"),
        ("cd /x && git add a", "git commit -m \""),
    ])
    func followups(previous: String, next: String) {
        #expect(predict(after: previous).suggestions.first?.resultingLine == next)
    }

    @Test(arguments: ["mkdir a b", "mkdir $HOME/x", "mkdir 'a\u{1b}[2J'", "mkdir a\u{202E}b", "mkdir -- -rf", "mkdir `id`"])
    func unfaithfulArgumentsAreNotCopied(previous: String) {
        #expect(predict(after: previous).suggestions.isEmpty)
    }

    @Test func aHostileArgumentStaysOneWord() {
        let line = predict(after: "mkdir 'x; id && y'").suggestions.first?.resultingLine ?? ""
        #expect(CommandLexer.commands(in: line) == [["cd", "x; id && y"]])
    }

    @Test func destructiveAndSecretLinesAreNeverOffered() {
        // Classifier input only; nothing runs these.
        let bad = [
            entry("rm -rf build", 9, after: ["make": 9]), entry("git push --force", 9, after: ["make": 9]),
            entry("export TOKEN=abc", 9, after: ["make": 9]),
        ]
        #expect(predict(after: "make", bad).suggestions.isEmpty)
        #expect(predict(after: "make", bad).ghost == "")
        #expect(complete("git push --f", bad).suggestions.allSatisfy { !DestructiveClassifier.isDestructive($0.resultingLine) })
        #expect(complete("export T", bad).suggestions.isEmpty)
        #expect(!complete("rmm x", names: ["x"]).suggestions.contains { $0.resultingLine == "rm x" })
        // Someone already typing one still gets the file name, but not dimmed.
        let file = complete("rm no", listings: ["~": ["notes"]])
        #expect(file.suggestions.first?.title == "notes")
        #expect(file.ghost == "")
    }

    @Test func blockedLinesAreNotOfferedByAnyLayer() {
        let blocked: Set = ["git push", "cd x"]
        #expect(predict(after: "git commit -m a", [entry("git push", 9, after: ["git commit -m a": 9])], blocked: blocked)
            .suggestions.isEmpty)
        #expect(predict(after: "mkdir x", blocked: blocked).suggestions.isEmpty)
        #expect(complete("git pus", blocked: blocked).suggestions.isEmpty)
    }
}

@Suite struct LearningTests {
    @Test func remembersTheFolderAndThePreviousCommand() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HistoryStore(url: url)
        #expect(store.record("git push ", host: "a", directory: "/r", after: "git commit -m x") == "git push")
        store.record("git push", host: "a", directory: "/r", after: "export TOKEN=abc")
        store.record("git push", host: "a", directory: " hidden", after: nil)
        let saved = HistoryStore(url: url).entries(host: "a")[0]
        #expect(saved.count == 3)
        #expect(saved.directories == ["/r": 2])
        #expect(saved.after == ["git commit -m x": 1])
        #expect(store.record("export TOKEN=abc", host: "a") == nil)
    }

    @Test func placesAreCappedDroppingTheWeakest() {
        let store = HistoryStore()
        for _ in 0..<2 { store.record("ls", host: "a", directory: "/keep", after: "keep") }
        for number in 0..<20 { store.record("ls", host: "a", directory: "/d\(number)", after: "c\(number)") }
        let saved = store.entries(host: "a")[0]
        #expect(saved.directories.count == 8)
        #expect(saved.after.count == 8)
        #expect(saved.directories["/keep"] == 2)
        #expect(saved.directories["/d19"] == 1)
    }

    @Test func oldFilesLoadUnchanged() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data(#"{"a":[{"command":"ls","count":3,"lastUsed":0}]}"#.utf8).write(to: url)
        let store = HistoryStore(url: url)
        #expect(store.loadProblem == nil)
        #expect(store.entries(host: "a") == [
            HistoryEntry(command: "ls", count: 3, lastUsed: Date(timeIntervalSinceReferenceDate: 0))
        ])
    }

    @Test func blockingForgetsTheLineUntilHistoryIsCleared() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let store = HistoryStore(url: url)
        store.record("make bad", host: "a")
        store.record("ls", host: "a", after: "make bad")
        store.block("make bad", host: "a")
        store.record("make bad", host: "a")
        store.record("ls", host: "a", after: "make bad")
        let again = HistoryStore(url: url)
        #expect(again.entries(host: "a").map(\.command) == ["ls"])
        #expect(again.entries(host: "a")[0].after.isEmpty)
        #expect(again.blocked(host: "a") == ["make bad"])
        #expect(again.blocked(host: "b").isEmpty)
        again.clear(host: "a")
        #expect(HistoryStore(url: url).blocked(host: "a").isEmpty)
    }

    @Test func blockedLinesDoNotCrowdOutHistory() {
        let store = HistoryStore()
        store.block("blocked", host: "a")
        for number in 0..<(HistoryStore.maximumEntriesPerHost + 5) {
            store.record("echo \(number)", host: "a", at: Date(timeIntervalSinceReferenceDate: Double(number)))
        }
        #expect(store.entries(host: "a").count == HistoryStore.maximumEntriesPerHost)
        #expect(store.blocked(host: "a") == ["blocked"])
    }
}

/// A connection whose output the test writes itself, to hold back or withhold the echo.
private final class ScriptedTransport: TerminalTransport, @unchecked Sendable {
    private let queue = TransportEventQueue()
    let events: AsyncStream<TransportEvent>
    private let lock = NSLock()
    private var bytes: [UInt8] = []

    init() {
        events = queue.makeStream()
    }

    var written: String {
        lock.lock()
        defer { lock.unlock() }
        return String(decoding: bytes, as: UTF8.self)
    }

    func output(_ text: String) { queue.push(.output(Array(text.utf8))) }
    func start(size: TerminalSize) async throws { queue.push(.state(.connected)) }
    func write(_ new: [UInt8]) {
        lock.lock()
        defer { lock.unlock() }
        bytes += new
    }
    func resize(_ size: TerminalSize) {}
    func probe(_ probe: ReadOnlyProbe) async throws -> ProbeResult { ProbeResult(lines: []) }
    func close() async { queue.finish() }
}

@MainActor
private struct Wire {
    let surface = HeadlessSurface()
    let transport = ScriptedTransport()
    let history = HistoryStore()
    let session: SessionController

    init(_ setUp: (HistoryStore) -> Void = { _ in }) async {
        setUp(history)
        let transport = transport
        session = SessionController(historyKey: "wire", history: history) { _ in transport }
        session.surface = surface
        surface.controller = session
        session.connect()
        let session = session
        await eventually("connected") { session.state == .connected }
        await show("me@box:~$ ")
    }

    func show(_ text: String) async {
        let revision = session.outputRevision
        transport.output(text)
        await eventually("output") { session.outputRevision != revision }
    }

    func send(_ text: String) { session.send(Array(text.utf8)) }

    /// Typing that the far end echoes at once.
    func type(_ text: String) async {
        for character in text {
            send(String(character))
            await show(String(character))
        }
    }

    var titles: [String] { session.completions.suggestions.map(\.title) }

    static func usual(_ store: HistoryStore) {
        for _ in 0..<3 { store.record("make test", host: "wire") }
    }
}

@MainActor
@Suite struct FlickerTests {
    @Test func typingIntoTheDimmedTextNeverBlanksIt() async {
        let wire = await Wire(Wire.usual)
        await wire.type("ma")
        #expect(wire.session.ghost == "ke test")
        let bar = wire.titles
        #expect(!bar.isEmpty)

        wire.send("k")
        #expect(wire.session.ghost == "e test")
        #expect(wire.session.ghostLead == 1)
        #expect(wire.titles == bar)
        wire.send("e")
        #expect(wire.session.ghost == " test")
        #expect(wire.session.ghostLead == 2)
        #expect(!wire.session.acceptGhost(), "nothing is accepted against an unconfirmed line")
        #expect(!wire.session.acceptGhostWord())
        #expect(!wire.session.accept(wire.session.completions.suggestions[0]))

        // Half the echo arrives.
        await wire.show("k")
        #expect(wire.session.ghost == " test")
        #expect(wire.session.ghostLead == 1)
        #expect(wire.titles == bar)
        await wire.show("e")
        #expect(wire.session.ghost == " test")
        #expect(wire.session.ghostLead == 0)
        #expect(wire.session.acceptGhost())
        #expect(wire.transport.written == "make test")
    }

    @Test func otherOutputDoesNotBlankItEither() async {
        let wire = await Wire(Wire.usual)
        await wire.type("ma")
        wire.send("k")
        await wire.show("\u{1b}]0;title\u{7}")
        #expect(wire.session.ghost == "e test")
    }

    @Test func theTerminalIsToldAfterTheLastChange() async {
        let wire = await Wire(Wire.usual)
        let session = wire.session
        var told = ""
        session.onScreenChange = { [weak session] in
            guard let session else { return }
            told = "\(session.outputRevision) \(session.ghost) \(session.ghostLead)"
        }
        await wire.type("ma")
        #expect(told == "\(session.outputRevision) ke test 0")
        wire.send("k")
        #expect(told == "\(session.outputRevision) e test 1")
        await wire.show("k")
        #expect(told == "\(session.outputRevision) e test 0")
        wire.send("x")
        #expect(told == "\(session.outputRevision)  0")
    }

    @Test func aDifferentKeyKeepsTheBarAndDropsTheDimmedText() async {
        let wire = await Wire(Wire.usual)
        await wire.type("make t")
        let bar = wire.titles
        wire.send("x")
        #expect(wire.session.ghost == "")
        #expect(wire.titles == bar)
        await wire.show("x")
        #expect(wire.titles != bar)
    }

    @Test func anEchoThatDisagreesClears() async {
        let wire = await Wire(Wire.usual)
        await wire.type("ma")
        wire.send("k")
        await wire.show("*")
        #expect(wire.session.ghost == "")
        #expect(wire.session.completions == .empty)
    }

    @Test func controlKeysClearAtOnce() async {
        let wire = await Wire(Wire.usual)
        for key in ["\r", "\t", "\u{1b}[A", "\u{03}"] {
            await wire.type("ma")
            wire.send(key)
            #expect(wire.session.completions == .empty)
            #expect(wire.session.ghost == "")
            await wire.show("\r\nme@box:~$ ")
        }
    }

    @Test func withoutAnEchoNothingStaysShown() async {
        let wire = await Wire { store in
            for _ in 0..<3 { store.record("make test", host: "wire", after: "read -s x") }
        }
        await wire.type("read -s x")
        wire.send("\r")
        await wire.show("\r\nsecret$ ")
        // It looks like a shell, so the usual next command shows until something is typed.
        #expect(wire.session.ghost == "make test")
        wire.send("m")
        wire.send("y")
        await eventually("cleared") { wire.session.completions == .empty && wire.session.ghost == "" }
        #expect(wire.session.ghostLead == 0)
        wire.send("secretword")
        #expect(wire.session.completions == .empty)
        await wire.show("\r\nme@box:~$ ")
        #expect(wire.history.entries(host: "wire").allSatisfy { !$0.command.contains("secretword") })
        #expect(wire.history.entries(host: "wire").allSatisfy { $0.after.keys.allSatisfy { !$0.hasPrefix("my") } })
    }

    @Test func acceptsOneWordAtATime() async {
        let wire = await Wire { store in
            for _ in 0..<3 { store.record("cat notes/today.txt extra", host: "wire") }
        }
        await wire.type("ca")
        #expect(wire.session.acceptGhostWord())
        #expect(wire.transport.written == "cat")
        await wire.show("t")
        #expect(wire.session.acceptGhostWord())
        #expect(wire.transport.written == "cat notes/")
        #expect(SessionController.firstWord(of: " My\\ Folder/x y") == " My\\ Folder/")
        #expect(SessionController.firstWord(of: " a b") == " a")
        #expect(SessionController.firstWord(of: "") == "")
    }
}

@MainActor
@Suite struct PromptTests {
    @Test func busyFromReturnUntilThePromptIsBack() async {
        let wire = await Wire()
        #expect(!wire.session.isBusy)
        #expect(wire.session.canInsert)
        #expect(wire.session.currentText == "")
        await wire.type("make")
        #expect(!wire.session.isBusy)
        #expect(!wire.session.canInsert)
        #expect(wire.session.currentText == "make")
        wire.send("\r")
        #expect(wire.session.isBusy)
        await wire.show("\r\n")
        #expect(wire.session.isBusy)
        // Output that only looks a little like a prompt.
        for partial in ["Downloading 45% ", "\r\nPrice in $", "\r\nName: ", "\r\n>>> ", "\r\nrows # of 3"] {
            await wire.show(partial)
            #expect(wire.session.isBusy, "\(partial.debugDescription)")
            #expect(!wire.session.canInsert)
        }
        await wire.show("\r\nme@box:~/x$ ")
        #expect(!wire.session.isBusy)
        #expect(wire.session.canInsert)
    }

    @Test func aPromptThatIsNotKnownStaysBusyUntilTheShellMarksIt() async {
        let wire = await Wire()
        await wire.type("ls")
        wire.send("\r")
        await wire.show("\r\nλ ")
        #expect(wire.session.isBusy)
        await wire.show("\u{1b}]133;B\u{7}")
        await eventually("marked") { !wire.session.isBusy }
        #expect(wire.session.canInsert)
    }

    @Test func aClearedScreenCountsAsAPrompt() async {
        let wire = await Wire()
        await wire.type("clear")
        wire.send("\r")
        await wire.show("\u{1b}[H\u{1b}[2Jme@box:~$ ")
        #expect(!wire.session.isBusy)
    }

    @Test func theEmulatorAnsweringAQueryChangesNothing() async {
        let wire = await Wire(Wire.usual)
        await wire.type("ma")
        // Cursor position, device attributes, focus and a colour reply.
        for reply in ["\u{1b}[5;10R", "\u{1b}[?62;22c", "\u{1b}[I", "\u{1b}]11;rgb:0/0/0\u{7}"] {
            wire.send(reply)
            #expect(wire.session.ghost == "ke test", "\(reply.debugDescription)")
        }
        #expect(wire.session.acceptGhost())
        #expect(!LineTracker.isEmulatorReply(Array("\u{1b}".utf8)), "the Escape key is the user's")
        #expect(!LineTracker.isEmulatorReply(Array("\u{1b}[13;2u".utf8)))
    }

    @Test func fullScreenIsBusyAndDisconnectedIsNot() async {
        let wire = await Wire()
        await wire.show("\u{1b}[?1049h")
        #expect(wire.session.isBusy)
        #expect(!wire.session.canInsert)
        wire.session.disconnect()
        #expect(!wire.session.isBusy)
        #expect(!wire.session.canInsert)
        #expect(wire.session.currentText == nil)
    }

    @Test func insertsOnlySafeLinesAtAnEmptyPrompt() async {
        let wire = await Wire()
        // Never typed: each is refused before anything is sent.
        for bad in ["", "ls\n", "ls\r", "a\u{1b}[31m", "a\tb", "a\u{202E}b", "rm -rf x", "sudo reboot"] {
            #expect(!wire.session.insert(bad), "\(bad.debugDescription)")
        }
        #expect(wire.transport.written == "")
        #expect(wire.session.insert("echo hi"))
        #expect(wire.transport.written == "echo hi")
        #expect(!wire.session.insert("echo again"), "the line is no longer empty")
        await wire.show("echo hi")
        #expect(!wire.session.insert("echo again"))
        #expect(wire.session.currentText == "echo hi")
    }

    @Test func theNextCommandIsOfferedOnAnEmptyLine() async {
        let rig = await Rig()
        #expect(rig.session.completions == .empty, "nothing has been run yet")
        await rig.type("mkdir demo")
        await rig.enter()
        await rig.waitForPrompt()
        await eventually("prediction") { rig.session.completions.suggestions.first?.title == "cd demo" }
        #expect(rig.session.ghost == "")
        #expect(rig.session.workingDirectory == "/home/guest")
        #expect(!rig.session.isBusy)

        rig.session.predictsNextCommand = false
        #expect(rig.session.completions == .empty)
        rig.session.predictsNextCommand = true
        #expect(rig.session.accept(rig.session.completions.suggestions[0]))
        await eventually("typed") { rig.lastLine.hasSuffix("$ cd demo") }
        #expect(rig.commands == ["mkdir demo"], "accepting never presses Return")
    }

    @Test func habitsAreLearntAndDrawnAfterThreeTimes() async {
        let rig = await Rig()
        for _ in 0..<3 {
            for command in ["pwd", "whoami"] {
                await rig.type(command)
                await rig.enter()
                await rig.waitForPrompt()
            }
        }
        await rig.type("pwd")
        await rig.enter()
        await rig.waitForPrompt()
        await eventually("dimmed") { rig.session.ghost == "whoami" }
        #expect(rig.session.completions.suggestions.first?.detail == "Often next")
        let entry = rig.history.entries(host: "practice").first { $0.command == "whoami" }
        #expect(entry?.after == ["pwd": 3])
        #expect(entry?.directories == ["/home/guest": 3])
        // An empty Return keeps the offer.
        await rig.enter()
        await rig.waitForPrompt()
        await eventually("still") { rig.session.ghost == "whoami" }

        rig.session.block(rig.session.completions.suggestions[0])
        #expect(rig.session.ghost == "")
        #expect(!rig.session.completions.suggestions.contains { $0.title == "whoami" })
    }

    @Test func aRunningProgramIsBusy() async {
        let rig = await Rig()
        await rig.type("ollama run llama3.2")
        await rig.enter()
        await eventually("chat") { rig.lastLine.hasPrefix(">>>") }
        #expect(rig.session.isBusy)
        #expect(!rig.session.canInsert)
        await rig.type("/bye")
        await rig.enter()
        await rig.waitForPrompt()
        #expect(!rig.session.isBusy)
    }
}
