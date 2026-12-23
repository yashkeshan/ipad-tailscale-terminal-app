import Foundation

public enum SuggestionKind: String, Sendable {
    case history, command, subcommand, option, path, branch
    /// A usual next step from the bundled table.
    case next
    /// The line with a typing slip put right.
    case correction
}

/// One thing the user can accept.
public struct Suggestion: Equatable, Identifiable, Sendable {
    /// The word, file or whole line being offered.
    public var title: String
    /// Why it is offered, in plain words.
    public var detail: String
    public var kind: SuggestionKind
    /// Characters to erase before inserting.
    public var deleteCount: Int
    /// Text to type. Never contains a newline or other control character.
    public var insertion: String
    /// The line after accepting.
    public var resultingLine: String
    /// True when accepting only adds to what is typed, so it can be shown as ghost text.
    public var isPrefix: Bool

    public var id: String { resultingLine }

    /// Bytes to send to the shell. Accepting never presses Return.
    public var keystrokes: [UInt8] {
        [UInt8](repeating: 0x7F, count: deleteCount) + Array(insertion.utf8)
    }
}

/// Remote facts gathered by probes.
public struct RemoteContext: Equatable, Sendable {
    public var workingDirectory: String?
    public var listings: [String: [String]]
    public var commandNames: [String] {
        didSet { installed = Set(commandNames) }
    }
    public var branches: [String: [String]]
    private var installed: Set<String>

    public init(
        workingDirectory: String? = nil, listings: [String: [String]] = [:],
        commandNames: [String] = [], branches: [String: [String]] = [:]
    ) {
        self.workingDirectory = workingDirectory
        self.listings = listings
        self.commandNames = commandNames
        self.branches = branches
        installed = Set(commandNames)
    }

    /// Whether the computer has a command, or nil when that can't be told: the list hasn't
    /// arrived, or it lacks `ls` and so can't be a whole one.
    public func has(_ command: String) -> Bool? {
        if installed.contains(command) { return true }
        return installed.contains("ls") && !CompletionEngine.shellWords.contains(command) ? false : nil
    }
}

public struct Completions: Equatable, Sendable {
    public var suggestions: [Suggestion]
    /// Probes that would add suggestions.
    public var needs: [ReadOnlyProbe]

    /// The dimmed text to draw after the cursor. Empty unless the engine is confident,
    /// because a wrong guess costs more than no guess. It is the first suggestion's text.
    public var ghost: String

    public init(suggestions: [Suggestion], needs: [ReadOnlyProbe], ghost: String = "") {
        self.suggestions = suggestions
        self.needs = needs
        self.ghost = ghost
    }

    public static let empty = Completions(suggestions: [], needs: [])
}

/// Turns the typed line into ranked suggestions. Pure: all facts come in as arguments.
public struct CompletionEngine: Sendable {
    /// What fits in the suggestion bar.
    public static let limit = 3
    // Ranking. A history line's score is how often and how lately it was used, times
    // (1 + afterBoost x share of runs after the previous command), times
    // (1 + directoryBoost x share of runs in this folder).
    static let afterBoost = 2.0
    static let directoryBoost = 1.0
    /// Lines used twice, or used in this folder, rank above any catalogue word.
    static let provenWeight = 1000.0
    /// A line used once ranks below subcommands and branches, so a slip made once doesn't
    /// outrank the right word.
    static let onceWeight = 550.0
    /// Times a line followed the previous one before it is predicted, and drawn dimmed.
    static let predictAfter = 2
    static let ghostAfter = 3
    /// Commands whose last argument must already exist.
    static let readsPaths: Set<String> = ["cd", "cat", "less", "more", "head", "tail", "ls", "source", ".", "wc", "file", "stat", "du", "bat"]
    /// Shell words that no list of programs holds, so they aren't taken for slips.
    static let builtins: Set<String> = [
        "alias", "bg", "builtin", "case", "cd", "command", "do", "done", "echo", "elif", "else", "esac", "eval", "exec",
        "exit", "export", "fg", "fi", "for", "function", "help", "history", "if", "jobs", "local", "logout", "popd",
        "printf", "pushd", "pwd", "read", "return", "set", "shift", "source", "test", "then", "trap", "type", "umask",
        "unalias", "unset", "wait", "which", "while",
    ]
    /// Never listed as programs: the shell's own words, and tools that install a function.
    static let shellWords = builtins.union(["conda", "mamba", "nvm"])
    /// Words ranked above their neighbours when nothing else distinguishes them, most used
    /// first: with three places, `git ` should offer `status` before `pull`.
    static let commonWords = [
        "status", "add", "commit", "push", "pull", "checkout", "logs", "ps", "list", "run", "install", "get", "apply",
        "git", "cd", "ls", "cat", "docker", "python3", "ollama", "ssh", "kubectl",
        "claude", "codex", "hermes", "gemini", "opencode", "aider", "goose",
    ]
    public var catalogue: Catalogue
    public var followups: Followups
    public var limit: Int

    public init(catalogue: Catalogue = .bundled, followups: Followups = .bundled, limit: Int = CompletionEngine.limit) {
        self.catalogue = catalogue
        self.followups = followups
        self.limit = limit
    }

    private struct Ranked {
        var suggestion: Suggestion
        /// 0 for exact prefix, 1 for fuzzy.
        var tier: Int
        var weight: Double
    }

    public func complete(
        line: String, history: [HistoryEntry], context: RemoteContext, previous: String? = nil,
        blocked: Set<String> = [], now: Date = Date()
    ) -> Completions {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
              line.count <= HistoryStore.maximumCommandLength else { return .empty }
        let lexed = CommandLexer.lex(line)
        if lexed.inComment { return .empty }
        var ranked: [Ranked] = []
        var needs: [ReadOnlyProbe] = []
        addHistory(line: line, history: history, context: context, previous: previous, now: now, into: &ranked)
        addArguments(line: line, lexed: lexed, context: context, into: &ranked, needs: &needs)
        addCorrection(line: line, history: history, context: context, into: &ranked)

        ranked.sort {
            if $0.tier != $1.tier { return $0.tier < $1.tier }
            if $0.weight != $1.weight { return $0.weight > $1.weight }
            if $0.suggestion.title.count != $1.suggestion.title.count {
                return $0.suggestion.title.count < $1.suggestion.title.count
            }
            return $0.suggestion.title < $1.suggestion.title
        }
        // Someone already typing such a line still gets its file names and words.
        let typedRisky = DestructiveClassifier.isDestructive(line)
        let typedSecret = SecretDetector.looksSecret(line)
        var seen = Set<String>()
        var result: [Suggestion] = []
        for item in ranked where result.count < limit {
            let s = item.suggestion
            let completesAWord = s.kind != .history && s.kind != .correction
            guard s.resultingLine != line, ShellText.isSafeCandidate(s.resultingLine),
                  !blocked.contains(s.resultingLine),
                  !DestructiveClassifier.isDestructive(s.resultingLine) || (typedRisky && completesAWord),
                  !SecretDetector.looksSecret(s.resultingLine) || (typedSecret && completesAWord),
                  seen.insert(s.resultingLine).inserted else { continue }
            result.append(s)
        }
        var ghost = ""
        if let first = result.first,
           isConfident(first, line: line, current: lexed.current, history: history, context: context, ranked: ranked) {
            ghost = first.insertion
        }
        return Completions(suggestions: result, needs: needs, ghost: ghost)
    }

    /// The next command, for an empty line after `previous` was run.
    public func predict(
        after previous: String, history: [HistoryEntry], context: RemoteContext, blocked: Set<String> = [],
        now: Date = Date()
    ) -> Completions {
        func offerable(_ command: String) -> Bool {
            ShellText.isSafeCandidate(command) && !blocked.contains(command)
                && !DestructiveClassifier.isDestructive(command) && !SecretDetector.looksSecret(command)
                && !namesMissingPath(command, context: context)
        }
        func suggestion(_ command: String, _ detail: String, _ kind: SuggestionKind) -> Suggestion {
            Suggestion(
                title: command, detail: detail, kind: kind, deleteCount: 0, insertion: command,
                resultingLine: command, isPrefix: true)
        }
        let own = history.filter { $0.after[previous, default: 0] >= Self.predictAfter && offerable($0.command) }
            .sorted {
                let a = $0.after[previous, default: 0], b = $1.after[previous, default: 0]
                if a != b { return a > b }
                let x = $0.score(now: now), y = $1.score(now: now)
                return x != y ? x > y : $0.command < $1.command
            }
        var result = own.prefix(limit).map { suggestion($0.command, "Often next", .history) }
        for command in followups.next(after: previous) where result.count < limit {
            guard offerable(command), !result.contains(where: { $0.resultingLine == command }) else { continue }
            result.append(suggestion(command, "Usual next step", .next))
        }
        // Tools that are started in a folder, once it's known that they are there. The ones
        // used most come first.
        var needs: [ReadOnlyProbe] = []
        let tools = followups.tools(after: previous)
        if !tools.isEmpty, context.commandNames.isEmpty { needs = [.commandNames] }
        func uses(_ tool: String) -> Int {
            history.reduce(0) { $0 + ($1.command == tool || $1.command.hasPrefix(tool + " ") ? $1.count : 0) }
        }
        let found = tools.filter { context.has($0) == true }.map { (name: $0, uses: uses($0)) }
        for tool in found.enumerated().sorted(by: { ($1.element.uses, $0.offset) < ($0.element.uses, $1.offset) })
            .map(\.element.name) where result.count < limit {
            guard offerable(tool), !result.contains(where: { $0.resultingLine == tool }) else { continue }
            result.append(suggestion(tool, catalogue.commands[tool]?.description ?? "Installed here", .command))
        }
        // Only the user's own habit is sure enough to draw at the cursor.
        var ghost = ""
        if let first = own.first, first.after[previous, default: 0] >= Self.ghostAfter { ghost = first.command }
        return Completions(suggestions: result, needs: needs, ghost: ghost)
    }

    private func isConfident(
        _ first: Suggestion, line: String, current: LexedWord, history: [HistoryEntry], context: RemoteContext,
        ranked: [Ranked]
    ) -> Bool {
        guard first.isPrefix, first.deleteCount == 0, !first.insertion.isEmpty,
              !DestructiveClassifier.isDestructive(first.resultingLine) else { return false }
        // Every word or file that fits, beside the lines used before.
        let words = Set(ranked.filter { $0.tier == 0 && $0.suggestion.kind != .history }.map(\.suggestion.resultingLine))
        let isOnlyWord = line.count >= 2 && current.value.count >= 2 && words == [first.resultingLine]
        if first.kind == .history {
            guard let entry = history.first(where: { $0.command == first.resultingLine }) else { return false }
            if line.count == 1 { return entry.count >= 3 }
            return entry.count >= 2 || isOnlyWord
                || context.workingDirectory.map { entry.directories[$0, default: 0] > 0 } == true
        }
        // More words after a whole command are an idea, not the rest of what is being typed.
        return isOnlyWord && !(first.kind == .subcommand && first.insertion.hasPrefix(" "))
    }

    private func addHistory(
        line: String, history: [HistoryEntry], context: RemoteContext, previous: String?, now: Date,
        into ranked: inout [Ranked]
    ) {
        for entry in history {
            let command = entry.command
            let isPrefix = command.hasPrefix(line)
            guard command != line, entry.blocked != true,
                  isPrefix || (line.count >= 3 && Self.isSubsequence(line, of: command)),
                  ShellText.isSafeCandidate(command), !DestructiveClassifier.isDestructive(command),
                  !namesMissingPath(command, context: context) else { continue }
            let count = Double(max(1, entry.count))
            let follows = previous.map { entry.after[$0, default: 0] } ?? 0
            let here = context.workingDirectory.map { entry.directories[$0, default: 0] } ?? 0
            let score = entry.score(now: now) * (1 + Self.afterBoost * min(1, Double(follows) / count))
                * (1 + Self.directoryBoost * min(1, Double(here) / count))
            let detail = if follows >= Self.predictAfter {
                "Often next"
            } else if here > 0 {
                "Used here"
            } else if entry.count >= 2 {
                "Used \(entry.count) times"
            } else {
                "Used once"
            }
            let proven = entry.count >= 2 || here > 0
            let weight = if proven {
                Self.provenWeight + score
            } else if isPrefix {
                Self.onceWeight + min(score, 40)
            } else {
                100 + score
            }
            let suggestion = Suggestion(
                title: command, detail: detail, kind: .history,
                deleteCount: isPrefix ? 0 : line.unicodeScalars.count,
                insertion: isPrefix ? String(command.unicodeScalars.dropFirst(line.unicodeScalars.count)) : command,
                resultingLine: command, isPrefix: isPrefix)
            ranked.append(Ranked(suggestion: suggestion, tier: isPrefix ? 0 : 1, weight: weight))
        }
    }

    /// True when the line reads a file or folder that a fetched listing shows isn't there.
    private func namesMissingPath(_ command: String, context: RemoteContext) -> Bool {
        guard !command.contains("<"), !command.contains(">"), let words = CommandLexer.commands(in: command).first,
              let name = words.first, Self.readsPaths.contains(name),
              // The last argument, so that option values such as `-n 5` aren't taken for files.
              var path = words.dropFirst().last(where: { !$0.hasPrefix("-") && Int($0) == nil })
        else { return false }
        if path.contains(where: { "$*?[{`".contains($0) }) { return false }
        if path.hasPrefix("~") && !path.hasPrefix("~/") { return false }
        while path.count > 1, path.hasSuffix("/") { path.removeLast() }
        // Both the folder that holds it and, for a relative path, its first part here.
        var checks = [Self.splitPath(path)]
        if !path.hasPrefix("/"), !path.hasPrefix("~"), let slash = path.firstIndex(of: "/") {
            checks.append(("", String(path[..<slash])))
        }
        for (directory, base) in checks where !base.isEmpty && base != "." && base != ".." && base != "-" {
            // An empty listing may be a probe that failed, and a full one was cut off.
            guard let resolved = Self.resolve(directory, cwd: context.workingDirectory),
                  let listing = context.listings[resolved], !listing.isEmpty, listing.count < 1000 else { continue }
            if !listing.contains(base) && !listing.contains(base + "/") { return true }
        }
        return false
    }

    /// `gti status` becomes `git status`, offered in the bar and never as dimmed text.
    private func addCorrection(
        line: String, history: [HistoryEntry], context: RemoteContext, into ranked: inout [Ranked]
    ) {
        let word = String(line.prefix { $0 != " " })
        guard word.count >= 3, word.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "_-".contains($0)) }),
              !Self.builtins.contains(word), catalogue.commands[word] == nil else { return }
        var familiar = Set(catalogue.commands.keys)
        familiar.formUnion(history.compactMap { $0.command.split(separator: " ").first.map(String.init) })
        familiar.remove(word)
        // A line run before with this word means it is real, whatever it looks like.
        if history.contains(where: { ($0.command == word || $0.command.hasPrefix(word + " ")) && $0.count >= 2 }) { return }
        guard !familiar.contains(where: { $0.hasPrefix(word) }),
              !context.commandNames.contains(where: { $0.hasPrefix(word) }) else { return }
        // Well known commands come first: a whole PATH has too many near neighbours.
        var near = familiar.filter { Self.isOneSlip(word, $0) }
        if near.isEmpty { near = Set(context.commandNames.filter { Self.isOneSlip(word, $0) }) }
        guard near.count == 1, let right = near.first, ShellText.isSafeCandidate(right) else { return }
        let fixed = right + line.dropFirst(word.count)
        ranked.append(Ranked(
            suggestion: Suggestion(
                title: fixed, detail: "Likely typo", kind: .correction, deleteCount: line.unicodeScalars.count,
                insertion: fixed, resultingLine: fixed, isPrefix: false),
            tier: 0, weight: Self.provenWeight))
    }

    /// One letter added, missing or wrong, or two neighbours swapped.
    static func isOneSlip(_ typed: String, _ name: String) -> Bool {
        let a = Array(typed.utf8), b = Array(name.utf8)
        guard abs(a.count - b.count) <= 1, a != b else { return false }
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start, end < b.count - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        let x = a[start..<(a.count - end)], y = b[start..<(b.count - end)]
        if x.count <= 1 && y.count <= 1 { return true }
        return x.count == 2 && y.count == 2 && x.first == y.last && x.last == y.first
    }

    private func addArguments(
        line: String, lexed: LexedLine, context: RemoteContext,
        into ranked: inout [Ranked], needs: inout [ReadOnlyProbe]
    ) {
        let current = lexed.current
        // The typed word must end the line, or erasing it would erase something else.
        guard line.hasSuffix(current.raw) else { return }

        if lexed.expectsRedirectTarget {
            addPaths(line: line, current: current, directoriesOnly: false, context: context, into: &ranked, needs: &needs)
            return
        }
        guard let commandName = lexed.words.first else {
            if current.value.isEmpty { return }
            if current.value.contains("/") || current.value.hasPrefix("~") || current.value.hasPrefix(".") {
                addPaths(line: line, current: current, directoriesOnly: false, context: context, into: &ranked, needs: &needs)
                return
            }
            guard current.quote == .none else { return }
            addCommands(line: line, current: current, context: context, into: &ranked)
            if let spec = catalogue.commands[current.value], current.raw == current.value {
                addUsual(spec, after: line + " ", typed: "", weight: 450, into: &ranked, lead: " ")
            }
            if context.commandNames.isEmpty {
                needs.append(.commandNames)
            } else {
                for name in context.commandNames where catalogue.commands[name] == nil {
                    addWord(name, detail: "Command on this host", kind: .command, line: line, current: current, weight: 300, into: &ranked, allowFuzzy: false)
                }
            }
            return
        }

        var spec = catalogue.commands[(commandName as NSString).lastPathComponent]
        var positional = 0
        for word in lexed.words.dropFirst() where !word.hasPrefix("-") {
            if let next = spec?.subcommands[word], positional == 0 {
                spec = next
            } else {
                positional += 1
            }
        }

        if current.value.hasPrefix("-") {
            if let spec, lexed.words.count == 1, current.raw == current.value {
                addUsual(spec, after: line, typed: current.value, weight: 650, into: &ranked)
            }
            for (option, description) in spec?.options ?? [:] {
                addWord(option, detail: description, kind: .option, line: line, current: current, weight: 500, into: &ranked, allowFuzzy: false)
            }
            return
        }

        if let spec, lexed.words.count == 1, current.quote == .none, current.raw == current.value {
            addUsual(spec, after: line, typed: current.value, weight: 650, into: &ranked)
        }
        if let spec, positional == 0, !spec.subcommands.isEmpty, current.quote == .none {
            for (name, sub) in spec.subcommands {
                addWord(name, detail: sub.description, kind: .subcommand, line: line, current: current, weight: 600, into: &ranked)
            }
        }

        let kind: ArgumentKind
        if let spec {
            kind = spec.argument ?? (spec.subcommands.isEmpty ? .path : .none)
        } else {
            kind = .path
        }
        let looksLikePath = current.value.contains("/") || current.value.hasPrefix("~") || current.value.hasPrefix(".")
        switch kind {
        case .none:
            if looksLikePath {
                addPaths(line: line, current: current, directoriesOnly: false, context: context, into: &ranked, needs: &needs)
            }
        case .path:
            addPaths(line: line, current: current, directoriesOnly: false, context: context, into: &ranked, needs: &needs)
        case .directory:
            addPaths(line: line, current: current, directoriesOnly: true, context: context, into: &ranked, needs: &needs)
        case .gitBranch:
            if let cwd = context.workingDirectory {
                if let branches = context.branches[cwd] {
                    for branch in branches where ShellText.isSafeCandidate(branch) {
                        addWord(branch, detail: "Branch", kind: .branch, line: line, current: current, weight: 700, into: &ranked)
                    }
                } else {
                    needs.append(.gitBranches(directory: cwd))
                }
            }
        case .command:
            if current.value.isEmpty { return }
            addCommands(line: line, current: current, context: context, into: &ranked)
        }
    }

    /// The commands of the catalogue, without those the computer is known not to have.
    private func addCommands(line: String, current: LexedWord, context: RemoteContext, into ranked: inout [Ranked]) {
        for (name, spec) in catalogue.commands {
            let found = context.has(name)
            guard found != false, found == true || !spec.onlyWhenFound else { continue }
            addWord(name, detail: spec.description, kind: .command, line: line, current: current, weight: 500, into: &ranked)
        }
    }

    /// What usually follows a command, in the catalogue's order.
    private func addUsual(
        _ spec: CommandSpec, after line: String, typed: String, weight: Double, into ranked: inout [Ranked],
        lead: String = ""
    ) {
        for (index, usual) in spec.usual.enumerated() where usual.text.hasPrefix(typed) && usual.text != typed {
            let rest = String(usual.text.dropFirst(typed.count))
            ranked.append(Ranked(
                suggestion: Suggestion(
                    title: usual.text, detail: usual.description, kind: .subcommand, deleteCount: 0,
                    insertion: lead + rest, resultingLine: line + rest, isPrefix: true),
                tier: 0, weight: weight + 1 - Double(index) / 100))
        }
    }

    /// Adds a catalogue word or branch name.
    private func addWord(
        _ word: String, detail: String, kind: SuggestionKind, line: String, current: LexedWord,
        weight: Double, into ranked: inout [Ranked], allowFuzzy: Bool = true
    ) {
        guard ShellText.isSafeCandidate(word) else { return }
        let typed = current.value
        let common = Self.commonWords.firstIndex(of: word).map { Self.commonWords.count - $0 } ?? 0
        let weight = weight + Double(common) / Double(Self.commonWords.count)
        if word.hasPrefix(typed) {
            guard word != typed else { return }
            let rest = String(word.unicodeScalars.dropFirst(typed.unicodeScalars.count))
            guard let insertion = ShellText.escape(rest, in: current.quote, atWordStart: typed.isEmpty) else { return }
            ranked.append(Ranked(
                suggestion: Suggestion(
                    title: word, detail: detail, kind: kind, deleteCount: 0, insertion: insertion,
                    resultingLine: line + insertion, isPrefix: true),
                tier: 0, weight: weight))
        } else if allowFuzzy, typed.count >= 2, current.quote == .none,
                  word.first?.lowercased() == typed.first?.lowercased(), Self.isSubsequence(typed, of: word),
                  let insertion = ShellText.escape(word, in: .none, atWordStart: true) {
            ranked.append(Ranked(
                suggestion: Suggestion(
                    title: word, detail: detail, kind: kind, deleteCount: current.raw.unicodeScalars.count,
                    insertion: insertion, resultingLine: String(line.dropLast(current.raw.count)) + insertion,
                    isPrefix: false),
                tier: 1, weight: weight))
        }
    }

    /// The directory to list and the partial name, for a typed path.
    static func splitPath(_ value: String) -> (directory: String, base: String) {
        if value == "~" { return ("", "~") }
        guard let slash = value.lastIndex(of: "/") else { return ("", value) }
        return (String(value[...slash]), String(value[value.index(after: slash)...]))
    }

    /// An absolute or home relative form of a typed directory, or nil if it can't be known.
    static func resolve(_ directory: String, cwd: String?) -> String? {
        if directory.hasPrefix("/") || directory.hasPrefix("~/") { return directory }
        guard let cwd, cwd.hasPrefix("/") || cwd.hasPrefix("~") else { return nil }
        if directory.isEmpty { return cwd }
        return cwd.hasSuffix("/") ? cwd + directory : cwd + "/" + directory
    }

    private func addPaths(
        line: String, current: LexedWord, directoriesOnly: Bool, context: RemoteContext,
        into ranked: inout [Ranked], needs: inout [ReadOnlyProbe]
    ) {
        let (directory, base) = Self.splitPath(current.value)
        // `$VAR`, globs and `~user` can't be resolved without running the shell.
        if current.value.contains("$") || current.value.contains("*") || current.value.contains("?") { return }
        if current.value.hasPrefix("~"), current.value != "~", !current.value.hasPrefix("~/") { return }
        guard base != "~", let resolved = Self.resolve(directory, cwd: context.workingDirectory) else { return }
        guard let listing = context.listings[resolved] else {
            let probe = ReadOnlyProbe.listDirectory(resolved)
            if probe.command != nil { needs.append(probe) }
            return
        }
        for entry in listing {
            let isDirectory = entry.hasSuffix("/")
            let name = isDirectory ? String(entry.dropLast()) : entry
            // Names come from the server and may be hostile.
            guard ShellText.isSafeCandidate(name), !name.contains("/") else { continue }
            if directoriesOnly && !isDirectory { continue }
            if name.hasPrefix(".") && !base.hasPrefix(".") { continue }
            let tail = isDirectory ? "/" : ""
            if name.hasPrefix(base) {
                let rest = String(name.unicodeScalars.dropFirst(base.unicodeScalars.count))
                if rest.isEmpty && tail.isEmpty { continue }
                guard let escaped = ShellText.escape(rest, in: current.quote, atWordStart: current.value.isEmpty) else { continue }
                var insertion = escaped + tail
                // A bare name starting with "-" would be read as an option.
                if current.value.isEmpty, name.hasPrefix("-") { insertion = "./" + insertion }
                ranked.append(Ranked(
                    suggestion: Suggestion(
                        title: name + tail, detail: isDirectory ? "Folder" : "File", kind: .path,
                        deleteCount: 0, insertion: insertion, resultingLine: line + insertion, isPrefix: true),
                    tier: 0, weight: isDirectory ? 450 : 400))
            } else if base.count >= 2, current.quote == .none,
                      name.lowercased().hasPrefix(base.lowercased()) || Self.isSubsequence(base.lowercased(), of: name.lowercased()) {
                // Keep the typed directory and replace only the last part.
                guard let slashRange = current.raw.lastIndex(of: "/").map({ current.raw.index(after: $0) })
                        ?? Optional(current.raw.startIndex),
                      let escaped = ShellText.escape(name, in: .none, atWordStart: directory.isEmpty) else { continue }
                let rawBase = current.raw[slashRange...]
                var insertion = escaped + tail
                if directory.isEmpty, name.hasPrefix("-") { insertion = "./" + insertion }
                ranked.append(Ranked(
                    suggestion: Suggestion(
                        title: name + tail, detail: isDirectory ? "Folder" : "File", kind: .path,
                        deleteCount: rawBase.unicodeScalars.count, insertion: insertion,
                        resultingLine: String(line.dropLast(rawBase.count)) + insertion, isPrefix: false),
                    tier: 1, weight: isDirectory ? 450 : 400))
            }
        }
    }

    static func isSubsequence(_ needle: String, of haystack: String) -> Bool {
        var index = haystack.startIndex
        for character in needle {
            guard let found = haystack[index...].firstIndex(of: character) else { return false }
            index = haystack.index(after: found)
        }
        return true
    }
}
