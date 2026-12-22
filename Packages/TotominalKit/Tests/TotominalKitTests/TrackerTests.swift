import Testing
@testable import TotominalKit

/// Drives the tracker against a real emulator, playing the part of the remote shell.
@MainActor
struct Shell {
    let surface: HeadlessSurface
    var tracker = LineTracker()
    var submitted: [String] = []

    init(cols: Int = 80, rows: Int = 24) {
        surface = HeadlessSurface(cols: cols, rows: rows)
    }

    mutating func output(_ text: String) {
        surface.feed(text)
        let extra = tracker.rowsNeeded.flatMap { surface.screenState(rows: $0) }
        if let line = tracker.update(screen: surface.screen, resolving: extra) { submitted.append(line) }
    }

    mutating func key(_ text: String) {
        tracker.userSent(Array(text.utf8), screen: surface.screen)
    }

    /// Types characters that the remote side echoes, one at a time.
    mutating func type(_ text: String) {
        for character in text {
            key(String(character))
            output(String(character))
        }
    }

    var line: String? { tracker.current(screen: surface.screen)?.text }
    var isAtEnd: Bool? { tracker.current(screen: surface.screen)?.isAtEnd }
}

@MainActor
@Suite struct TrackerTests {
    @Test func readsWhatIsTypedAfterThePrompt() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("git ch")
        #expect(shell.line == "git ch")
        #expect(shell.isAtEnd == true)
        shell.key("\u{7F}")
        shell.output("\u{8} \u{8}")
        #expect(shell.line == "git c")
    }

    @Test func staysQuietUntilEchoArrives() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.key("l")
        shell.key("s")
        #expect(shell.line == nil)
        shell.output("l")
        #expect(shell.line == nil, "half echoed input must not be completed")
        shell.output("s")
        #expect(shell.line == "ls")
    }

    @Test func unechoedInputIsNeverReportedOrSaved() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("su")
        shell.key("\r")
        shell.output("\r\nPassword: ")
        shell.key("h")
        shell.key("u")
        shell.key("n")
        #expect(shell.line == nil)
        shell.key("\r")
        shell.output("\r\nme@box:~$ ")
        #expect(shell.submitted == ["su"])
    }

    @Test func unechoedInputAtAShellPromptIsNeverSaved() {
        // `read -s` leaves the prompt looking like a shell's.
        var shell = Shell()
        shell.output("secret$ ")
        for character in "hunter2" { shell.key(String(character)) }
        shell.output("")
        #expect(shell.line == nil)
        shell.key("\r")
        shell.output("\r\nme@box:~$ ")
        #expect(shell.submitted.isEmpty)
    }

    @Test func maskedPasswordIsNotReported() {
        var shell = Shell()
        shell.output("Password$ ")
        shell.key("a")
        shell.output("*")
        shell.key("b")
        shell.output("*")
        #expect(shell.line == nil)
    }

    @Test func submittedLineIsReadFromTheScreen() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("echo hi")
        // Return is sent before the newline is echoed.
        shell.key("\r")
        #expect(shell.submitted.isEmpty)
        shell.output("\r\nhi\r\nme@box:~$ ")
        #expect(shell.submitted == ["echo hi"])
    }

    @Test func typeAheadWithLatencyStillRecordsTheWholeLine() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        for character in "uname -a" { shell.key(String(character)) }
        shell.key("\r")
        shell.output("uname -a\r\nLinux\r\nme@box:~$ ")
        #expect(shell.submitted == ["uname -a"])
    }

    @Test func outputThatScrollsTheLineAwayStillRecordsIt() {
        var shell = Shell(rows: 5)
        shell.output("me@box:~$ ")
        shell.type("seq 40")
        shell.key("\r")
        shell.output("\r\n" + (1...40).map(String.init).joined(separator: "\r\n") + "\r\nme@box:~$ ")
        #expect(shell.submitted == ["seq 40"])
    }

    @Test func historyRecallIsReadFromTheScreen() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.key("\u{1b}[A")
        shell.output("git log --oneline")
        #expect(shell.line == "git log --oneline")
        shell.key("\r")
        shell.output("\r\nme@box:~$ ")
        #expect(shell.submitted == ["git log --oneline"])
    }

    @Test func shellTabCompletionIsFollowed() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("cd Doc")
        shell.key("\t")
        shell.output("uments/")
        #expect(shell.line == "cd Documents/")
    }

    @Test func listingAfterTabRedrawsThePromptLower() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("cd D")
        shell.key("\t")
        shell.output("\r\nDesktop/  Documents/\r\nme@box:~$ cd D")
        #expect(shell.line == "cd D")
    }

    @Test func clearScreenWithControlLIsFollowed() {
        var shell = Shell()
        shell.output("one\r\ntwo\r\nme@box:~$ ")
        shell.type("ls -l")
        shell.key("\u{0C}")
        shell.output("\u{1b}[H\u{1b}[2Jme@box:~$ ls -l")
        #expect(shell.line == "ls -l")
    }

    @Test func wrappedLinesAreJoined() {
        var shell = Shell(cols: 20)
        shell.output("me@box:~$ ")
        let command = "echo abcdefghijklmnopqrstuvwxyz0123456789"
        shell.type(command)
        #expect(shell.line == command)
        shell.key("\r")
        shell.output("\r\nme@box:~$ ")
        #expect(shell.submitted == [command])
    }

    @Test func lineExactlyFillingTheRowKeepsItsLastCharacter() {
        var shell = Shell(cols: 20)
        shell.output("me@box:~$ ")
        shell.type("echo abcde")
        #expect(shell.line == "echo abcde")
    }

    @Test func wideCharactersAreReadOnce() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("echo 蛍 é")
        #expect(shell.line == "echo 蛍 é")
    }

    @Test func cursorInTheMiddleIsNotAtTheEnd() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("echo hello")
        shell.key("\u{1b}[D")
        shell.output("\u{8}")
        #expect(shell.line == "echo hell")
        #expect(shell.isAtEnd == false)
    }

    @Test func rightPromptIsIgnored() {
        var shell = Shell(cols: 40)
        shell.output("me@box % \u{1b}7\u{1b}[34Gmain ✓\u{1b}8")
        shell.type("ls")
        #expect(shell.line == "ls")
        #expect(shell.isAtEnd == true)
        shell.key("\r")
        shell.output("\r\nme@box % ")
        #expect(shell.submitted == ["ls"])
    }

    @Test func fullScreenProgramsSuspendTracking() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("vim")
        shell.key("\r")
        shell.output("\r\n\u{1b}[?1049h\u{1b}[H")
        #expect(shell.submitted == [])
        shell.type("ihello$ ")
        #expect(shell.line == nil)
        shell.output("\u{1b}[?1049l")
        shell.output("me@box:~$ ")
        shell.type("ls")
        #expect(shell.line == "ls")
    }

    @Test(arguments: [">>> ", "... ", "mysql> ", "Enter name: ", "> ", "Continue? [y/N] "])
    func programPromptsAreNotShellPrompts(prompt: String) {
        var shell = Shell()
        shell.output(prompt)
        shell.type("hello")
        #expect(shell.line == nil)
        shell.key("\r")
        shell.output("\r\n")
        #expect(shell.submitted.isEmpty)
    }

    @Test(arguments: ["me@box:~$ ", "root@box:/# ", "me@mac ~ % ", "❯ ", "➜  lantern git:(main) ✗ ", "me@box ~/src> "])
    func commonShellPromptsAreRecognised(prompt: String) {
        var shell = Shell()
        shell.output(prompt)
        shell.type("ls")
        #expect(shell.line == "ls")
    }

    @Test func shellMarksIdentifyAnUnusualPrompt() {
        var shell = Shell()
        shell.output("λ ")
        let screen = shell.surface.screen
        shell.tracker.promptMarked(row: screen.cursorRow, column: screen.cursorColumn)
        shell.type("ls")
        #expect(shell.line == "ls")
    }

    @Test func shellMarksDoNotVouchForLaterProgramPrompts() {
        var shell = Shell()
        shell.output("λ ")
        let screen = shell.surface.screen
        shell.tracker.promptMarked(row: screen.cursorRow, column: screen.cursorColumn)
        shell.type("repl")
        shell.key("\r")
        shell.output("\r\n>>> ")
        shell.type("hello")
        #expect(shell.line == nil)
        shell.key("\r")
        shell.output("\r\n>>> ")
        #expect(shell.submitted == ["repl"])
    }

    @Test func interruptStartsOver() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.type("sleep 9")
        shell.key("\u{03}")
        shell.output("^C\r\nme@box:~$ ")
        shell.type("pwd")
        #expect(shell.line == "pwd")
    }

    @Test func emulatorRepliesAreNotTreatedAsTyping() {
        var shell = Shell()
        shell.output("Password$ ")
        // Cursor position report, device attributes and focus events.
        shell.key("\u{1b}[5;10R")
        shell.key("\u{1b}[?62;22c")
        shell.key("\u{1b}[I")
        shell.output("surprise")
        #expect(shell.line == nil)
    }

    @Test func bracketedPasteCountsAsTyping() {
        var shell = Shell()
        shell.output("me@box:~$ ")
        shell.key("\u{1b}[200~echo pasted\u{1b}[201~")
        shell.output("echo pasted")
        #expect(shell.line == "echo pasted")
    }
}
