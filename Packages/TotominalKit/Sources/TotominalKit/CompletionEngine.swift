import Foundation

public enum SuggestionKind: String, Sendable {
    case history, command, subcommand, option, path, branch
}

/// One thing the user can accept.
public struct Suggestion: Equatable, Identifiable, Sendable {
    /// Text shown on the chip.
    public var title: String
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
    public var commandNames: [String]
    public var branches: [String: [String]]

    public init(
        workingDirectory: String? = nil, listings: [String: [String]] = [:],
        commandNames: [String] = [], branches: [String: [String]] = [:]
    ) {
        self.workingDirectory = workingDirectory
        self.listings = listings
        self.commandNames = commandNames
        self.branches = branches
    }
}

public struct Completions: Equatable, Sendable {
    public var suggestions: [Suggestion]
    /// Probes that would add suggestions.
    public var needs: [ReadOnlyProbe]

    public static let empty = Completions(suggestions: [], needs: [])

    /// The dimmed text to draw after the cursor.
    public var ghost: String {
        guard let first = suggestions.first, first.isPrefix, first.deleteCount == 0,
              !DestructiveClassifier.isDestructive(first.resultingLine) else { return "" }
        return first.insertion
    }
}

/// Turns the typed line into ranked suggestions. Pure: all facts come in as arguments.
public struct CompletionEngine: Sendable {
    public static let limit = 24
    /// Words ranked above their neighbours when nothing else distinguishes them.
    static let commonWords: Set<String> = [
        "add", "apply", "checkout", "commit", "get", "install", "list", "logs", "ps", "pull", "push",
        "run", "status", "docker", "git", "kubectl", "ls", "cd", "cat", "python3", "ollama", "ssh",
    ]
    public var catalogue: Catalogue

    public init(catalogue: Catalogue = .bundled) {
        self.catalogue = catalogue
    }

    private struct Ranked {
        var suggestion: Suggestion
        /// 0 for exact prefix, 1 for fuzzy.
        var tier: Int
        var weight: Double
    }

    public func complete(
        line: String, history: [HistoryEntry], context: RemoteContext, now: Date = Date()
    ) -> Completions {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty,
              line.count <= HistoryStore.maximumCommandLength else { return .empty }
        let lexed = CommandLexer.lex(line)
        if lexed.inComment { return .empty }
        var ranked: [Ranked] = []
        var needs: [ReadOnlyProbe] = []
        addHistory(line: line, history: history, now: now, into: &ranked)
        addArguments(line: line, lexed: lexed, context: context, into: &ranked, needs: &needs)

        ranked.sort {
            if $0.tier != $1.tier { return $0.tier < $1.tier }
            if $0.weight != $1.weight { return $0.weight > $1.weight }
            if $0.suggestion.title.count != $1.suggestion.title.count {
                return $0.suggestion.title.count < $1.suggestion.title.count
            }
            return $0.suggestion.title < $1.suggestion.title
        }
        var seen = Set<String>()
        var result: [Suggestion] = []
        for item in ranked where result.count < Self.limit {
            let s = item.suggestion
            guard s.resultingLine != line, ShellText.isSafeCandidate(s.resultingLine),
                  seen.insert(s.resultingLine).inserted else { continue }
            result.append(s)
        }
        return Completions(suggestions: result, needs: needs)
    }

    private func addHistory(line: String, history: [HistoryEntry], now: Date, into ranked: inout [Ranked]) {
        for entry in history {
            let command = entry.command
            guard command != line, ShellText.isSafeCandidate(command),
                  !DestructiveClassifier.isDestructive(command) else { continue }
            if command.hasPrefix(line) {
                let suffix = String(command.unicodeScalars.dropFirst(line.unicodeScalars.count))
                ranked.append(Ranked(
                    suggestion: Suggestion(
                        title: command, detail: "History", kind: .history, deleteCount: 0,
                        insertion: suffix, resultingLine: command, isPrefix: true),
                    tier: 0, weight: 1000 + entry.score(now: now)))
            } else if line.count >= 3, Self.isSubsequence(line, of: command) {
                ranked.append(Ranked(
                    suggestion: Suggestion(
                        title: command, detail: "History", kind: .history,
                        deleteCount: line.unicodeScalars.count, insertion: command,
                        resultingLine: command, isPrefix: false),
                    tier: 1, weight: 100 + entry.score(now: now)))
            }
        }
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
            for (name, spec) in catalogue.commands {
                addWord(name, detail: spec.description, kind: .command, line: line, current: current, weight: 500, into: &ranked)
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
            for (option, description) in spec?.options ?? [:] {
                addWord(option, detail: description, kind: .option, line: line, current: current, weight: 500, into: &ranked, allowFuzzy: false)
            }
            return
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
            for (name, sub) in catalogue.commands {
                addWord(name, detail: sub.description, kind: .command, line: line, current: current, weight: 500, into: &ranked)
            }
        }
    }

    /// Adds a catalogue word or branch name.
    private func addWord(
        _ word: String, detail: String, kind: SuggestionKind, line: String, current: LexedWord,
        weight: Double, into ranked: inout [Ranked], allowFuzzy: Bool = true
    ) {
        guard ShellText.isSafeCandidate(word) else { return }
        let typed = current.value
        let weight = weight + (Self.commonWords.contains(word) ? 1 : 0)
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
