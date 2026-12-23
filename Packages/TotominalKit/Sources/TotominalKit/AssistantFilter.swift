import Foundation

/// A command the assistant shows, after it has been checked.
public struct OfferedCommand: Identifiable, Equatable, Sendable {
    public var command: String
    public var explanation: String
    /// Why it can only be copied, or nil when it may be typed at the prompt.
    public var warning: String?

    public var id: String { command }

    public init(command: String, explanation: String, warning: String? = nil) {
        self.command = command
        self.explanation = explanation
        self.warning = warning
    }
}

/// Turns untrusted text, from a model or a file, into commands that may be shown. Nothing
/// here runs anything: the worst a command can do is be typed and then read by the user.
public enum AssistantFilter {
    public static let maximumResults = 3
    public static let maximumCommandLength = 400
    public static let maximumExplanationLength = 160

    /// `folder` is the name the model was given for the folder the shell is in.
    public static func offered(
        _ answers: [(command: String, explanation: String)], folder: String? = nil
    ) -> [OfferedCommand] {
        var seen: Set<String> = []
        var result: [OfferedCommand] = []
        for answer in answers {
            guard result.count < maximumResults,
                  let command = clean(answer.command).map({ staying(in: folder, $0) }),
                  seen.insert(command).inserted else { continue }
            result.append(OfferedCommand(
                command: command, explanation: plainText(answer.explanation, limit: maximumExplanationLength),
                warning: warning(for: command)))
        }
        return result
    }

    /// One safe line, or nil. Wrapping a model adds, such as code fences and a prompt sign,
    /// is removed. A command is never shortened, since half a command does something else.
    public static func clean(_ raw: String) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("```"), text.hasSuffix("```"), text.count >= 6 {
            text = String(text.dropFirst(3).dropLast(3))
            // The first line of a fence may name a language.
            var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            if lines.count > 1, ["", "bash", "sh", "zsh", "shell", "console"].contains(
                lines[0].trimmingCharacters(in: .whitespaces).lowercased()) {
                lines.removeFirst()
            }
            text = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Backticks around the whole line. Inside a command they run something, so stay.
        if text.count >= 2, text.hasPrefix("`"), text.hasSuffix("`"), !text.dropFirst().dropLast().contains("`") {
            text = String(text.dropFirst().dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while text.hasPrefix("$ ") {
            text = String(text.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        guard isShowable(text), isFinished(text), text != "$", !text.hasPrefix("#"), !text.hasPrefix("```")
        else { return nil }
        return text
    }

    /// Whether the shell would run the line, rather than wait for the rest of it.
    static func isFinished(_ command: String) -> Bool {
        CommandLexer.lex(command).current.quote == .none && !command.hasSuffix("|") && !command.hasSuffix("&&")
            && !(command.hasSuffix("\\") && !command.hasSuffix("\\\\"))
    }

    /// The model knows the current folder only by name, so a path that starts at `/name` is a
    /// guess. The shell is already there, so `.` is what was meant. A destructive line keeps the
    /// wrong path, which does nothing, rather than gaining the right one.
    static func staying(in folder: String?, _ command: String) -> String {
        guard let folder, !folder.isEmpty, !DestructiveClassifier.isDestructive(command) else { return command }
        let name = NSRegularExpression.escapedPattern(for: folder)
        return command.replacingOccurrences(
            of: "(?<=^|[\\s\"'=])/\(name)(?=$|[/\\s\"';|&)])", with: ".", options: .regularExpression)
    }

    /// Whether a line may be shown as a command at all.
    public static func isShowable(_ command: String) -> Bool {
        !command.isEmpty && command.count <= maximumCommandLength
            && !command.unicodeScalars.contains(where: isDisguising)
            && !SecretDetector.looksSecret(command)
    }

    /// Control, direction and invisible characters, and spaces that only look like a space.
    static func isDisguising(_ scalar: Unicode.Scalar) -> Bool {
        if ShellText.isUnsafeScalar(scalar) { return true }
        switch scalar.properties.generalCategory {
        case .format, .lineSeparator, .paragraphSeparator, .privateUse, .unassigned: return true
        case .spaceSeparator: return scalar != " "
        default: return false
        }
    }

    /// Untrusted words as one plain line, for explanations and computer names.
    public static func plainText(_ raw: String, limit: Int) -> String {
        let scalars = raw.unicodeScalars.map { isDisguising($0) ? " " : $0 }
        let text = String(String.UnicodeScalarView(scalars))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return text.count > limit ? text.prefix(limit - 1) + "…" : text
    }

    /// Why a destructive command is only offered to copy.
    public static func warning(for command: String) -> String? {
        guard DestructiveClassifier.isDestructive(command) else { return nil }
        let words = Set(CommandLexer.commands(in: command).flatMap { $0 }.map { ($0 as NSString).lastPathComponent })
        let reason: String
        if !words.isDisjoint(with: ["rm", "rmdir", "unlink", "shred", "srm"]) || words.contains("-delete") {
            reason = "It deletes files."
        } else if !words.isDisjoint(with: ["shutdown", "reboot", "halt", "poweroff"]) {
            reason = "It shuts down or restarts the computer."
        } else if !words.isDisjoint(with: ["kill", "killall", "pkill"]) {
            reason = "It stops running programs."
        } else if words.contains("git") {
            reason = "It can throw away Git work or history."
        } else {
            reason = "It can delete data or stop a service."
        }
        return reason + " You can only copy it."
    }
}

/// The commands that match what has been typed into the assistant.
public enum AssistantMatches {
    public static let limit = 6

    public struct Result: Equatable, Sendable {
        public var pinned: [OfferedCommand] = []
        public var history: [OfferedCommand] = []
        /// AI tools found on the computer.
        public var tools: [OfferedCommand] = []
        public var catalogue: [OfferedCommand] = []

        public var isEmpty: Bool { pinned.isEmpty && history.isEmpty && tools.isEmpty && catalogue.isEmpty }
    }

    /// Every word of the query must appear, in the command or, for the catalogue, its
    /// description. An empty query lists the pinned and the most used commands, and the AI
    /// tools that `context` shows are installed.
    public static func find(
        _ query: String, pinned: [String], history: [HistoryEntry], context: RemoteContext = RemoteContext(),
        catalogue: Catalogue = .bundled, now: Date = Date()
    ) -> Result {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        func matches(_ text: String) -> Bool {
            let text = text.lowercased()
            return words.allSatisfy(text.contains)
        }
        var seen: Set<String> = []
        func offer(_ command: String, _ explanation: String) -> OfferedCommand? {
            guard AssistantFilter.isShowable(command), seen.insert(command).inserted else { return nil }
            return OfferedCommand(
                command: command, explanation: explanation, warning: AssistantFilter.warning(for: command))
        }

        var result = Result()
        result.pinned = pinned.filter(matches).compactMap { offer($0, "Pinned") }
        let ranked = history.filter { matches($0.command) }.sorted {
            let a = $0.score(now: now), b = $1.score(now: now)
            return a != b ? a > b : $0.command < $1.command
        }
        for entry in ranked where result.history.count < limit {
            if let item = offer(entry.command, entry.count == 1 ? "Used once" : "Used \(entry.count) times") {
                result.history.append(item)
            }
        }
        for (name, spec) in catalogue.aiTools where context.has(name) == true {
            // With nothing typed the names are enough.
            let lines = [(name, spec.description)] + (words.isEmpty ? [] : spec.usual.map { ("\(name) \($0.text)", $0.description) })
            for (command, detail) in lines where result.tools.count < limit && matches(command + " " + spec.description) {
                if let item = offer(command, detail) { result.tools.append(item) }
            }
        }
        guard !words.isEmpty else { return result }

        var known: [(command: String, detail: String)] = []
        for (name, spec) in catalogue.commands {
            let found = context.has(name)
            guard found != false, found == true || !spec.onlyWhenFound else { continue }
            known.append((name, spec.description))
            for (sub, subSpec) in spec.subcommands {
                known.append(("\(name) \(sub)", subSpec.description))
            }
        }
        let found = known.filter { matches($0.command + " " + $0.detail) }.sorted {
            // A match in the command itself comes before one in its description.
            let a = matches($0.command), b = matches($1.command)
            if a != b { return a }
            return $0.command.count != $1.command.count ? $0.command.count < $1.command.count : $0.command < $1.command
        }
        for entry in found where result.catalogue.count < limit {
            if let item = offer(entry.command, entry.detail) { result.catalogue.append(item) }
        }
        return result
    }
}

/// What may be said about the folder a shell is in.
public enum RemoteFolder {
    /// `~/projects` in place of `/home/me/projects`.
    public static func abbreviated(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        var shown = path
        if parts.count >= 3, parts[0].isEmpty, parts[1] == "home" || parts[1] == "Users" {
            shown = (["~"] + parts.dropFirst(3).map(String.init)).joined(separator: "/")
        } else if path == "/root" || path.hasPrefix("/root/") {
            shown = "~" + path.dropFirst(5)
        }
        return AssistantFilter.plainText(shown, limit: 60)
    }

    /// The last part of the path, for the model. A home folder is named after its user, so
    /// it is left out, as is anything that could be a secret.
    public static func promptName(_ path: String?) -> String? {
        guard let path else { return nil }
        let short = abbreviated(path)
        guard short != "~", short != "/", let last = short.split(separator: "/").last.map(String.init),
              !SecretDetector.looksSecret(last) else { return nil }
        return AssistantFilter.plainText(last, limit: 64)
    }

    /// A guess at the system from where home folders are.
    public static func systemFamily(_ path: String?) -> String? {
        guard let path else { return nil }
        if path.hasPrefix("/Users/") { return "macOS" }
        if path.hasPrefix("/home/") || path == "/root" || path.hasPrefix("/root/") { return "Linux" }
        return nil
    }
}
