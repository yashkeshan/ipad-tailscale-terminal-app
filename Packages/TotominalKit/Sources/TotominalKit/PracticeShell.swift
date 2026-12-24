import Foundation

/// An offline, simulated shell so every feature can be tried without a server.
/// It is plain Swift acting on an in-memory file tree: nothing is executed, read from or
/// written to the iPad.
public struct PracticeShell: Sendable {
    public static let user = "guest"
    public static let hostName = "practice"
    static let home = "/home/guest"
    static let repository = "/home/guest/projects/spinner"

    public static let commandNames = [
        "cat", "cd", "clear", "colors", "date", "docker", "echo", "exit", "git", "help", "history",
        "hostname", "ls", "mkdir", "nvidia-smi", "ollama", "password-demo", "pwd", "reset", "seq", "top",
        "touch", "uname", "unicode", "whoami",
    ]

    private enum Mode: Sendable, Equatable {
        case shell
        case password
        case chat(model: String)
        case fullScreen
    }

    private var mode = Mode.shell
    private var line: [Character] = []
    private var cursor = 0
    private var cursorCells = 0
    private var columns = 80
    private var directory = PracticeShell.home
    private var directories: Set<String>
    private var files: [String: String]
    private var branches = ["main", "feature/smooth-spin", "fix/wobble-off"]
    private var branch = "main"
    private var history: [String] = []
    private var historyIndex: Int?
    private var escape: [Unicode.Scalar] = []
    private var pasting = false
    private var pendingUTF8: [UInt8] = []
    public private(set) var exitStatus: Int?

    public init() {
        directories = [
            "/", "/home", Self.home, "\(Self.home)/projects", Self.repository, "\(Self.repository)/src",
            "\(Self.home)/models", "\(Self.home)/Documents", "\(Self.home)/.config",
        ]
        files = [
            "\(Self.home)/README.txt": """
            Welcome to the practice shell.
            Everything here is simulated on this device. No server, no network.
            Try: help, ls, cd projects/spinner, git status, ollama list, colors, top
            """,
            "\(Self.home)/notes.md": "# Notes\n- A top stands up while it spins.\n",
            "\(Self.home)/.profile": "export LANG=en_US.UTF-8\n",
            "\(Self.repository)/README.md": "# spinner\nA pretend project for trying git completion.\n",
            "\(Self.repository)/main.py": "print(\"hello from the spinner\")\n",
            "\(Self.repository)/requirements.txt": "httpx\n",
            "\(Self.repository)/src/spin.py": "SPEED = \"fast\"\n",
            "\(Self.home)/models/Modelfile": "FROM llama3.2\n",
            "\(Self.home)/Documents/spin log.txt": "Spin 1: 42 seconds, a slow wobble at the end.\n",
        ]
    }

    public mutating func start(columns: Int) -> [UInt8] {
        self.columns = max(10, columns)
        var out = "\u{1b}[1;36mPractice shell\u{1b}[0m  (simulated)\r\n"
        out += "Type \u{1b}[1mhelp\u{1b}[0m to see what to try.\r\n"
        out += prompt()
        return Array(out.utf8)
    }

    /// Draws the command line again, as shells do for a new width. Until then its rows are as
    /// they were, cut where they no longer fit.
    public mutating func resize(columns: Int) -> [UInt8] {
        let old = self.columns
        self.columns = max(10, columns)
        guard self.columns != old, exitStatus == nil, mode != .fullScreen, mode != .password else { return [] }
        let above = (promptPrefix.count + cursorCells) / old
        var out = above > 0 ? "\u{1b}[\(above)A" : ""
        out += "\r\u{1b}[J" + prompt()
        redraw(into: &out, fromStart: true)
        return Array(out.utf8)
    }

    public var workingDirectory: String { directory }

    // MARK: Probes

    public func probe(_ probe: ReadOnlyProbe) -> ProbeResult {
        switch probe {
        case .commandNames:
            return ProbeResult(lines: Self.commandNames)
        case .listDirectory(let path):
            guard let target = resolve(path), directories.contains(target) else { return ProbeResult(lines: []) }
            return ProbeResult(lines: entries(of: target, hidden: true))
        case .gitBranches(let path):
            guard let target = resolve(path), isInRepository(target) else { return ProbeResult(lines: []) }
            return ProbeResult(lines: branches)
        }
    }

    // MARK: Input

    public mutating func input(_ bytes: [UInt8]) -> [UInt8] {
        guard exitStatus == nil else { return [] }
        var out = ""
        pendingUTF8 += bytes
        // Keep an incomplete trailing UTF-8 sequence for the next call.
        var complete = pendingUTF8.count
        var index = complete - 1
        while index >= 0, complete - index <= 3, pendingUTF8[index] & 0xC0 == 0x80 { index -= 1 }
        if index >= 0, pendingUTF8[index] >= 0xC0 {
            let need = pendingUTF8[index] >= 0xF0 ? 4 : pendingUTF8[index] >= 0xE0 ? 3 : 2
            if complete - index < need { complete = index }
        }
        let text = String(decoding: pendingUTF8[0..<complete], as: UTF8.self)
        pendingUTF8.removeFirst(complete)
        for scalar in text.unicodeScalars {
            handle(scalar, into: &out)
            if exitStatus != nil { break }
        }
        return Array(out.utf8)
    }

    private mutating func handle(_ scalar: Unicode.Scalar, into out: inout String) {
        if !escape.isEmpty {
            escape.append(scalar)
            if escape.count == 2, scalar == "[" || scalar == "O" { return }
            if escape.count > 2, !(0x40...0x7E).contains(scalar.value) { return }
            let sequence = String(String.UnicodeScalarView(escape.dropFirst()))
            escape = []
            key(sequence, into: &out)
            return
        }
        if mode == .fullScreen {
            if scalar == "q" || scalar.value == 3 {
                mode = .shell
                out += "\u{1b}[?25h\u{1b}[?1049l" + prompt()
            }
            return
        }
        switch scalar.value {
        case 0x1B: escape = [scalar]
        case 0x0D, 0x0A:
            if pasting { insert(" ", into: &out) } else { enter(into: &out) }
        case 0x03:
            out += "^C\r\n"
            mode = .shell
            resetLine()
            out += prompt()
        case 0x04:
            if line.isEmpty {
                if case .chat = mode {
                    mode = .shell
                    out += "\r\n" + prompt()
                } else if mode == .shell {
                    out += "logout\r\n"
                    exitStatus = 0
                }
            }
        case 0x7F, 0x08:
            guard cursor > 0 else { return }
            if mode == .password {
                line.removeLast()
                cursor -= 1
                return
            }
            line.remove(at: cursor - 1)
            cursor -= 1
            redraw(into: &out)
        case 0x01: move(to: 0, into: &out)
        case 0x05: move(to: line.count, into: &out)
        case 0x15:
            line.removeFirst(cursor)
            cursor = 0
            if mode != .password { redraw(into: &out) }
        case 0x0B:
            line.removeLast(line.count - cursor)
            redraw(into: &out)
        case 0x17:
            var start = cursor
            while start > 0, line[start - 1] == " " { start -= 1 }
            while start > 0, line[start - 1] != " " { start -= 1 }
            line.removeSubrange(start..<cursor)
            cursor = start
            redraw(into: &out)
        case 0x0C:
            guard mode != .password else { return }
            out += "\u{1b}[H\u{1b}[2J" + prompt()
            cursorCells = 0
            redraw(into: &out, fromStart: true)
        case 0x09:
            if mode == .shell { complete(into: &out) }
        case 0x00..<0x20: break
        default:
            insert(Character(scalar), into: &out)
        }
    }

    private mutating func key(_ sequence: String, into out: inout String) {
        if sequence == "[200~" { pasting = true; return }
        if sequence == "[201~" { pasting = false; return }
        guard mode != .fullScreen, mode != .password else { return }
        switch sequence {
        case "[D", "OD": move(to: max(0, cursor - 1), into: &out)
        case "[C", "OC": move(to: min(line.count, cursor + 1), into: &out)
        case "[H", "OH", "[1~": move(to: 0, into: &out)
        case "[F", "OF", "[4~": move(to: line.count, into: &out)
        case "[3~":
            guard cursor < line.count else { return }
            line.remove(at: cursor)
            redraw(into: &out)
        case "[A", "OA": recall(-1, into: &out)
        case "[B", "OB": recall(1, into: &out)
        default: break
        }
    }

    private mutating func recall(_ step: Int, into out: inout String) {
        guard mode == .shell, !history.isEmpty else { return }
        let next = (historyIndex ?? history.count) + step
        guard next >= 0, next <= history.count else { return }
        historyIndex = next
        line = next == history.count ? [] : Array(history[next])
        cursor = line.count
        redraw(into: &out)
    }

    // MARK: Line editing

    static func width(_ character: Character) -> Int {
        guard let v = character.unicodeScalars.first?.value else { return 0 }
        if (0x1100...0x115F).contains(v) || (0x2E80...0xA4CF).contains(v) || (0xAC00...0xD7A3).contains(v)
            || (0xF900...0xFAFF).contains(v) || (0xFF00...0xFF60).contains(v) || v >= 0x1F300 {
            return 2
        }
        return 1
    }

    private func cells(_ count: Int) -> Int {
        line.prefix(count).reduce(0) { $0 + Self.width($1) }
    }

    private var promptPrefix: String {
        switch mode {
        case .chat: ">>> "
        case .password: ""
        default: "\(Self.user)@\(Self.hostName):\(display(directory))$ "
        }
    }

    private mutating func insert(_ character: Character, into out: inout String) {
        if line.count >= 2000 { return }
        line.insert(character, at: cursor)
        cursor += 1
        if mode == .password { return }
        if cursor == line.count {
            out.append(character)
            cursorCells += Self.width(character)
            if (promptPrefix.count + cursorCells) % columns == 0 { out += " \r\u{1b}[K" }
        } else {
            redraw(into: &out)
        }
    }

    /// Moves the terminal cursor between two cell offsets counted from the prompt start.
    private func travel(from: Int, to: Int) -> String {
        var out = ""
        let rows = to / columns - from / columns
        if rows < 0 { out += "\u{1b}[\(-rows)A" }
        if rows > 0 { out += "\u{1b}[\(rows)B" }
        out += "\r"
        if to % columns > 0 { out += "\u{1b}[\(to % columns)C" }
        return out
    }

    private mutating func redraw(into out: inout String, fromStart: Bool = false) {
        let base = promptPrefix.count
        if !fromStart { out += travel(from: base + cursorCells, to: base) }
        // Erased first: afterwards it would undo the wrap of a line that just filled its row.
        out += "\u{1b}[J" + String(line)
        let end = base + cells(line.count)
        if !line.isEmpty, end % columns == 0 { out += " \r" }
        cursorCells = cells(cursor)
        out += travel(from: end, to: base + cursorCells)
    }

    private mutating func move(to position: Int, into out: inout String) {
        guard mode != .password else { return }
        let base = promptPrefix.count
        let old = cursorCells
        cursor = position
        cursorCells = cells(position)
        out += travel(from: base + old, to: base + cursorCells)
    }

    private mutating func resetLine() {
        line = []
        cursor = 0
        cursorCells = 0
        historyIndex = nil
    }

    private mutating func complete(into out: inout String) {
        let head = String(line.prefix(cursor))
        let lexed = CommandLexer.lex(head)
        let word = lexed.current.value
        var candidates: [String]
        if lexed.words.isEmpty {
            candidates = Self.commandNames.filter { $0.hasPrefix(word) }
        } else {
            let (folder, base) = CompletionEngine.splitPath(word)
            guard let target = resolve(folder.isEmpty ? "." : folder), directories.contains(target) else { return }
            candidates = entries(of: target, hidden: base.hasPrefix(".")).filter { $0.hasPrefix(base) }
                .map { folder + $0 }
        }
        guard !candidates.isEmpty, !word.isEmpty else { return }
        var common = candidates[0]
        for candidate in candidates.dropFirst() {
            while !candidate.hasPrefix(common) { common.removeLast() }
        }
        if common.count > word.count,
           let added = ShellText.escape(String(common.dropFirst(word.count)), in: lexed.current.quote, atWordStart: false) {
            for character in added { insert(character, into: &out) }
            if candidates.count == 1, !common.hasSuffix("/") { insert(" ", into: &out) }
        } else if candidates.count > 1 {
            out += "\r\n" + candidates.joined(separator: "  ") + "\r\n" + prompt()
            cursorCells = 0
            redraw(into: &out, fromStart: true)
        }
    }

    // MARK: Running commands

    private func prompt() -> String {
        if case .chat = mode { return "\u{1b}]133;A\u{7}>>> " }
        let shown = display(directory)
        return "\u{1b}]0;\(Self.user)@\(Self.hostName): \(shown)\u{7}\u{1b}]7;file://\(Self.hostName)\(percentEncoded(directory))\u{7}"
            + "\u{1b}]133;A\u{7}\u{1b}[1;32m\(Self.user)@\(Self.hostName)\u{1b}[0m:\u{1b}[1;34m\(shown)\u{1b}[0m$ \u{1b}]133;B\u{7}"
    }

    private func percentEncoded(_ path: String) -> String {
        path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
    }

    private mutating func enter(into out: inout String) {
        if mode == .password {
            out += "\r\nThanks. Nothing was stored.\r\n"
            mode = .shell
            resetLine()
            out += prompt()
            return
        }
        move(to: line.count, into: &out)
        let text = String(line)
        out += "\r\n"
        resetLine()
        if case .chat(let model) = mode {
            chat(text, model: model, into: &out)
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { history.append(text) }
        run(trimmed, into: &out)
        if exitStatus != nil { return }
        switch mode {
        case .shell, .chat: out += prompt()
        case .password, .fullScreen: break
        }
    }

    private mutating func chat(_ text: String, model: String, into out: inout String) {
        if text == "/bye" || text == "/exit" {
            mode = .shell
        } else if !text.isEmpty {
            out += "This is a pretend \(model). On your own computer, the real model would answer here.\r\n"
        }
        out += prompt()
    }

    private mutating func run(_ text: String, into out: inout String) {
        // `a && b` and `a; b` run in order; pipes are not simulated.
        let parts = text.replacingOccurrences(of: "&&", with: ";").split(separator: ";")
        for part in parts {
            let words = CommandLexer.commands(in: String(part)).first ?? []
            guard let name = words.first else { continue }
            execute(name, Array(words.dropFirst()), into: &out)
            if mode != .shell || exitStatus != nil { return }
        }
    }

    private mutating func execute(_ name: String, _ args: [String], into out: inout String) {
        func print(_ text: String) {
            out += text.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"
        }
        let operands = args.filter { !$0.hasPrefix("-") }
        switch name {
        case "help":
            print("""
            Simulated commands:
              ls cd pwd cat echo mkdir touch
              seq date uname whoami hostname
              history clear reset exit
              git status|branch|log|switch
                (in ~/projects/spinner)
              ollama list|ps|run <model>
              nvidia-smi   docker ps
              colors  unicode  password-demo
              top   (q quits)
            Tap a suggestion, or press Right
            Arrow to take the grey text.
            """)
        case "pwd": print(directory)
        case "cd":
            let target = resolve(operands.first ?? "~")
            if let target, directories.contains(target) {
                directory = target
            } else {
                print("cd: \(operands.first ?? ""): No such file or directory")
            }
        case "ls":
            let hidden = args.contains { $0.hasPrefix("-") && ($0.contains("a") || $0.contains("A")) }
            let path = operands.first ?? "."
            guard let target = resolve(path), directories.contains(target) else {
                if let target = resolve(path), files[target] != nil { print(path) } else { print("ls: \(path): No such file or directory") }
                return
            }
            let names = entries(of: target, hidden: hidden)
            if args.contains(where: { $0.hasPrefix("-") && $0.contains("l") }) {
                for entry in names {
                    let size = files["\(target)/\(entry)"]?.utf8.count ?? 4096
                    print("\(entry.hasSuffix("/") ? "drwxr-xr-x" : "-rw-r--r--")  \(Self.user)  \(size)\t\(coloured(entry))")
                }
            } else if !names.isEmpty {
                // Start a new row rather than splitting a name.
                var row: [String] = [], width = 0
                for name in names {
                    let needed = name.reduce(0) { $0 + Self.width($1) }
                    if !row.isEmpty, width + 2 + needed >= columns {
                        print(row.map(coloured).joined(separator: "  "))
                        row = []
                        width = 0
                    }
                    width += (row.isEmpty ? 0 : 2) + needed
                    row.append(name)
                }
                print(row.map(coloured).joined(separator: "  "))
            }
        case "cat":
            for path in operands {
                if let target = resolve(path), let content = files[target] {
                    print(content.hasSuffix("\n") ? String(content.dropLast()) : content)
                } else {
                    print("cat: \(path): No such file")
                }
            }
        case "echo": print(args.joined(separator: " "))
        case "mkdir":
            for path in operands {
                if let target = resolve(path), directories.count < 200 { directories.insert(target) }
            }
        case "touch":
            for path in operands {
                if let target = resolve(path), files[target] == nil, files.count < 200, directories.contains(parent(target)) {
                    files[target] = ""
                }
            }
        case "seq":
            let numbers = operands.compactMap { Int($0) }
            let (first, last) = numbers.count >= 2 ? (numbers[0], numbers[1]) : (1, numbers.first ?? 0)
            if last >= first, last - first < 10_000 {
                print((first...last).map(String.init).joined(separator: "\n"))
            } else {
                print("seq: give a range of at most 10000 numbers")
            }
        case "date": print(Date().formatted(date: .complete, time: .standard))
        case "uname": print(args.contains("-a") ? "PracticeOS practice 1.0 simulated" : "PracticeOS")
        case "whoami": print(Self.user)
        case "hostname": print(Self.hostName)
        case "history": print(history.enumerated().map { "  \($0.offset + 1)  \($0.element)" }.joined(separator: "\n"))
        case "clear": out += "\u{1b}[H\u{1b}[2J\u{1b}[3J"
        case "reset": out += "\u{1b}c"
        case "exit", "logout": exitStatus = 0
        case "git": git(args, into: &out)
        case "ollama":
            switch operands.first {
            case "list", "ls":
                print(columns < 50
                    ? "NAME             SIZE\nllama3.2:latest  2.0 GB\nqwen3:8b         5.2 GB"
                    : "NAME               SIZE      MODIFIED\nllama3.2:latest    2.0 GB    2 days ago\nqwen3:8b           5.2 GB    1 week ago")
            case "ps":
                print(columns < 62
                    ? "NAME      SIZE    PROCESSOR\nqwen3:8b  6.1 GB  100% GPU"
                    : "NAME       SIZE      PROCESSOR    UNTIL\nqwen3:8b   6.1 GB    100% GPU     4 minutes from now")
            case "run":
                let model = operands.dropFirst().first.map { String($0.prefix(20)) } ?? "llama3.2"
                print("Simulated chat with \(model).\nType /bye to leave.")
                mode = .chat(model: model)
            default: print("Try: ollama list, ps or run")
            }
        case "nvidia-smi":
            if columns < 62 {
                print("GPU 0  Practice GPU\nTemp 41C   Power 28W/300W\nMemory 6.1GB / 24.0GB   Util 3%")
            } else {
                print("""
                +-----------------------------------------------------------+
                | GPU  Name          Temp   Power      Memory-Usage    Util |
                |===========================================================|
                |   0  Practice GPU   41C   28W/300W   6.1GB / 24.0GB    3% |
                +-----------------------------------------------------------+
                """)
            }
        case "docker":
            if operands.first != "ps" {
                print("Try: docker ps")
            } else if columns < 62 {
                print("NAMES   IMAGE        STATUS\nwebui   open-webui   Up 3 days")
            } else {
                print("CONTAINER ID   IMAGE           STATUS        NAMES\n4f2a9c1b7e10   open-webui      Up 3 days     webui")
            }
        case "colors":
            for base in [40, 100] {
                out += (0..<8).map { "\u{1b}[\(base + $0)m    " }.joined() + "\u{1b}[0m\r\n"
            }
            for code in [31, 32, 33, 34, 35, 36] {
                out += "\u{1b}[\(code)mcolour \(code)\u{1b}[0m  \u{1b}[1;\(code)mbold\u{1b}[0m\r\n"
            }
            let cells = min(48, columns - 1)
            out += (0..<cells).map { cell in
                let shade = cell * 240 / max(1, cells - 1)
                return "\u{1b}[48;2;\(255 - shade);\(shade);160m "
            }.joined() + "\u{1b}[0m\r\n"
        case "unicode": print("Wide: 独 ほたる\nEmoji: ✨ 🔦 🌙\nBox: ┌─┬─┐ │ └─┴─┘\nAccents: é ñ ø")
        case "password-demo":
            out += "Password (not shown or saved): "
            mode = .password
        case "top":
            mode = .fullScreen
            out += "\u{1b}[?1049h\u{1b}[?25l\u{1b}[H\u{1b}[2J\u{1b}[7m Demo screen. Press q to quit. \u{1b}[0m\r\n\r\n"
            out += "  PID  CPU%  MEM%  COMMAND\r\n  101   3.1   8.4  ollama serve\r\n  214   0.7   1.2  sshd\r\n  377   0.1   0.3  spinner\r\n"
        case "rm", "mv", "cp", "sudo":
            print("\(name): the practice shell doesn't change or remove anything.")
        default:
            print("\(name): command not found. Type help.")
        }
    }

    private mutating func git(_ args: [String], into out: inout String) {
        func print(_ text: String) {
            out += text.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n"
        }
        guard isInRepository(directory) else {
            print("fatal: not a git repository (try: cd ~/projects/spinner)")
            return
        }
        let operands = args.filter { !$0.hasPrefix("-") }
        switch operands.first {
        case "status": print("On branch \(branch)\nnothing to commit, working tree clean")
        case "branch":
            print(branches.map { $0 == branch ? "* \u{1b}[32m\($0)\u{1b}[0m" : "  \($0)" }.joined(separator: "\n"))
        case "log":
            print("\u{1b}[33m9f3c2ab\u{1b}[0m Spin the top\n\u{1b}[33m41d8e07\u{1b}[0m Count the turns\n\u{1b}[33mc0a51f3\u{1b}[0m First spin")
        case "switch", "checkout":
            if let target = operands.dropFirst().first, branches.contains(target) {
                branch = target
                print("Switched to branch '\(target)'")
            } else {
                print("error: no such branch in the practice repository")
            }
        default: print("Try: git status, git branch, git log, git switch main")
        }
    }

    // MARK: Files

    private func isInRepository(_ path: String) -> Bool {
        path == Self.repository || path.hasPrefix(Self.repository + "/")
    }

    private func parent(_ path: String) -> String {
        let up = (path as NSString).deletingLastPathComponent
        return up.isEmpty ? "/" : up
    }

    private func display(_ path: String) -> String {
        if path == Self.home { return "~" }
        if path.hasPrefix(Self.home + "/") { return "~" + path.dropFirst(Self.home.count) }
        return path
    }

    func resolve(_ path: String) -> String? {
        var full = path
        if full == "~" { full = Self.home }
        if full.hasPrefix("~/") { full = Self.home + full.dropFirst(1) }
        if !full.hasPrefix("/") { full = directory + "/" + full }
        var parts: [Substring] = []
        for part in full.split(separator: "/") {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    private func entries(of folder: String, hidden: Bool) -> [String] {
        var names: [String] = []
        for path in directories where path != folder && parent(path) == folder {
            names.append((path as NSString).lastPathComponent + "/")
        }
        for path in files.keys where parent(path) == folder {
            names.append((path as NSString).lastPathComponent)
        }
        return names.filter { hidden || !$0.hasPrefix(".") }.sorted()
    }

    private func coloured(_ entry: String) -> String {
        entry.hasSuffix("/") ? "\u{1b}[1;34m\(entry)\u{1b}[0m" : entry
    }
}
