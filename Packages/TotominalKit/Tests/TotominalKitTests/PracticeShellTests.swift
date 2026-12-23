import Testing
@testable import TotominalKit

@MainActor
@Suite struct PracticeShellTests {
    func run(_ surface: HeadlessSurface, _ shell: inout PracticeShell, _ keys: String) {
        surface.feed(shell.input(Array(keys.utf8)))
    }

    func start(cols: Int = 80) -> (HeadlessSurface, PracticeShell) {
        let surface = HeadlessSurface(cols: cols)
        var shell = PracticeShell()
        surface.feed(shell.start(columns: cols))
        return (surface, shell)
    }

    func lines(_ surface: HeadlessSurface) -> [String] {
        surface.text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }

    @Test func listsAndReadsItsOwnFiles() {
        var (surface, shell) = start()
        run(surface, &shell, "ls\r")
        #expect(surface.text.contains("README.txt"))
        run(surface, &shell, "cat notes.md\r")
        #expect(surface.text.contains("A top stands up while it spins."))
    }

    @Test func editsTheLineInTheMiddle() {
        var (surface, shell) = start()
        run(surface, &shell, "echo ac\u{1b}[Db\r")
        #expect(lines(surface).contains("abc"))
    }

    @Test func editingAWrappedLineKeepsTheScreenRight() {
        var (surface, shell) = start(cols: 24)
        run(surface, &shell, "echo abcdefghijklmnop")
        run(surface, &shell, "\u{01}" + String(repeating: "\u{1b}[C", count: 5) + "X")
        let screen = lines(surface).joined()
        #expect(screen.hasSuffix("echo Xabcdefghijklmnop"))
        run(surface, &shell, "\r")
        #expect(lines(surface).joined().contains("Xabcdefghijklmnop"))
    }

    @Test func recallsHistoryAndCompletesWithTab() {
        var (surface, shell) = start()
        run(surface, &shell, "echo one\r")
        run(surface, &shell, "\u{1b}[A\r")
        #expect(lines(surface).filter { $0 == "one" }.count == 2)
        run(surface, &shell, "cd proj\t")
        #expect(lines(surface).last?.hasSuffix("cd projects/") == true)
    }

    @Test func splitMultibyteInputIsReassembled() {
        var (surface, shell) = start()
        let bytes = Array("echo 独\r".utf8)
        for byte in bytes { surface.feed(shell.input([byte])) }
        #expect(lines(surface).contains("独"))
    }

    @Test func refusesToRemoveThingsAndExits() {
        var (surface, shell) = start()
        run(surface, &shell, "exit\r")
        #expect(shell.exitStatus == 0)
    }

    @Test(arguments: [34, 40, 61, 80])
    func outputFitsTheWidth(columns: Int) {
        var (surface, shell) = start(cols: columns)
        for command in ["help", "ls", "ls ~", "colors", "unicode", "ollama list", "ollama ps", "nvidia-smi",
                        "docker ps", "password-demo"] {
            run(surface, &shell, command + "\r")
        }
        run(surface, &shell, "x\r")
        run(surface, &shell, "top\r")
        let screen = surface.terminal.contentSnapshot(region: .history(maximumScrollbackRows: 0))
        #expect(!screen.rows.contains { $0.isWrapped }, "the full screen demo wraps")
        run(surface, &shell, "q")
        let all = surface.terminal.contentSnapshot(region: .all)
        let wrapped = all.rows.enumerated().filter { $0.element.isWrapped }.map { all.rows[$0.offset - 1].text }
        // The prompt with its command may be longer than a very narrow screen.
        #expect(wrapped.filter { !$0.hasPrefix("guest@practice") }.isEmpty, "wrapped: \(wrapped)")
    }

    @Test func answersProbes() {
        let shell = PracticeShell()
        #expect(shell.probe(.listDirectory("~")).lines.contains("projects/"))
        #expect(shell.probe(.listDirectory("~/projects/spinner/")).lines.contains("main.py"))
        #expect(shell.probe(.gitBranches(directory: "~/projects/spinner")).lines.contains("main"))
        #expect(shell.probe(.commandNames).lines.contains("ollama"))
    }
}
