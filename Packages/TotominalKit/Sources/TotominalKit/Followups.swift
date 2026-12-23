import Foundation

/// Everyday next steps, offered before the user's own habits are known.
public struct Followups: Sendable {
    public struct Rule: Decodable, Sendable {
        /// Words the previous command starts with. `X` stands for its argument.
        var after: String
        var next: [String]
        /// "repository" when `X` is a clone address and the folder is named after it.
        var name: String?
        /// The next steps are tools that a computer may not have.
        var found: Bool?
    }

    var rules: [Rule]

    public static let bundled: Followups = {
        guard let url = Bundle.module.url(forResource: "followups", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let rules = try? JSONDecoder().decode([Rule].self, from: data)
        else { return Followups(rules: []) }
        return Followups(rules: rules)
    }()

    /// The usual next lines after a command, most likely first.
    public func next(after command: String) -> [String] {
        next(after: command, tools: false)
    }

    /// Tools that are often started after a command, to offer where they are installed.
    public func tools(after command: String) -> [String] {
        next(after: command, tools: true)
    }

    private func next(after command: String, tools: Bool) -> [String] {
        // In `a && b` the last one is what the next step follows.
        guard let words = CommandLexer.commands(in: command).last else { return [] }
        var result: [String] = []
        for rule in rules where (rule.found ?? false) == tools {
            var pattern = rule.after.split(separator: " ").map(String.init)
            let takesArgument = pattern.last == "X"
            if takesArgument { pattern.removeLast() }
            guard words.starts(with: pattern) else { continue }
            var argument = ""
            if takesArgument {
                let rest = words.dropFirst(pattern.count).filter { !$0.hasPrefix("-") }
                guard let value = Self.argument(Array(rest), name: rule.name), let escaped = Self.escaped(value)
                else { continue }
                argument = escaped
            }
            for template in rule.next {
                var line = template.split(separator: " ", omittingEmptySubsequences: false)
                    .map { $0.replacingOccurrences(of: "X", with: argument, options: .anchored) }
                    .joined(separator: " ")
                if command.hasPrefix("sudo "), line.hasPrefix(words[0] + " ") { line = "sudo " + line }
                result.append(line)
            }
        }
        return result
    }

    private static func argument(_ words: [String], name: String?) -> String? {
        guard name == "repository" else {
            // With two or more it can't be known which one is meant.
            return words.count == 1 ? words[0] : nil
        }
        guard var last = words.last else { return nil }
        let isAddress = last.contains("://") || last.contains("@") || last.hasSuffix(".git")
        // `git clone address folder` names the folder itself.
        if words.count > 1, !isAddress { return last }
        while last.hasSuffix("/") { last.removeLast() }
        if let cut = last.lastIndex(where: { $0 == "/" || $0 == ":" }) { last = String(last[last.index(after: cut)...]) }
        if last.hasSuffix(".git") { last.removeLast(4) }
        return last.isEmpty || last == "." || last == ".." ? nil : last
    }

    /// The argument quoted for the shell, or nil when it can't be copied faithfully.
    private static func escaped(_ value: String) -> String? {
        // Variables and globs would mean something else once escaped, and a name starting
        // with "-" would be read as an option.
        guard ShellText.isSafeCandidate(value), !value.hasPrefix("-"), !value.contains(where: { "$`*?".contains($0) })
        else { return nil }
        if value.hasPrefix("~/") {
            return ShellText.escape(String(value.dropFirst(2)), in: .none, atWordStart: false).map { "~/" + $0 }
        }
        return ShellText.escape(value, in: .none, atWordStart: true)
    }
}
