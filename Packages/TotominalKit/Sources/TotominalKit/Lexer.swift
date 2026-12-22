import Foundation

/// The word the cursor is in.
public struct LexedWord: Equatable, Sendable {
    /// The text as typed, including quotes and backslashes.
    public var raw: String
    /// The text the shell would see.
    public var value: String
    /// The quote still open at the cursor.
    public var quote: ShellText.QuoteStyle

    public static let empty = LexedWord(raw: "", value: "", quote: .none)
}

public struct LexedLine: Equatable, Sendable {
    /// Completed words of the command the cursor is in, with `sudo`, `env` and `VAR=x` removed.
    public var words: [String]
    public var current: LexedWord
    /// True after `<` or `>`, where only a file name makes sense.
    public var expectsRedirectTarget: Bool
    /// True inside a comment, where nothing should be offered.
    public var inComment: Bool
}

/// A small shell lexer: enough to know which command and argument the cursor is in.
public enum CommandLexer {
    private enum Token: Equatable {
        case word(String)
        case separator
        case open
        case close
        case redirect
    }

    private struct Result {
        var tokens: [Token] = []
        var current: LexedWord?
        var inComment = false
    }

    private static func tokenize(_ line: String) -> Result {
        var result = Result()
        var raw = ""
        var value = ""
        var hasWord = false
        var quote = ShellText.QuoteStyle.none
        let chars = Array(line)
        var i = 0

        func flush() {
            if hasWord { result.tokens.append(.word(value)) }
            raw = ""
            value = ""
            hasWord = false
        }

        while i < chars.count {
            let c = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            switch quote {
            case .single:
                raw.append(c)
                if c == "'" { quote = .none } else { value.append(c) }
            case .double:
                raw.append(c)
                if c == "\"" {
                    quote = .none
                } else if c == "\\", let next, "\"$`\\".contains(next) {
                    raw.append(next)
                    value.append(next)
                    i += 1
                } else {
                    value.append(c)
                }
            case .none:
                if c == "\\" {
                    raw.append(c)
                    hasWord = true
                    if let next {
                        raw.append(next)
                        value.append(next)
                        i += 1
                    }
                } else if c == "'" || c == "\"" {
                    raw.append(c)
                    hasWord = true
                    quote = c == "'" ? .single : .double
                } else if c == " " || c == "\t" {
                    flush()
                } else if c == "#" && !hasWord {
                    result.inComment = true
                    return result
                } else if c == "|" || c == ";" || c == "&" {
                    // `2>&1` is a redirect, not a separator.
                    if c == "&", result.tokens.last == .redirect, !hasWord {
                        i += 1
                        while i < chars.count, chars[i].isNumber || chars[i] == "-" { i += 1 }
                        result.tokens.removeLast()
                        continue
                    }
                    flush()
                    result.tokens.append(.separator)
                    if next == c || (c == "|" && next == "&") { i += 1 }
                } else if c == "$" && next == "(" {
                    flush()
                    result.tokens.append(.open)
                    i += 1
                } else if c == "(" {
                    flush()
                    result.tokens.append(.open)
                } else if c == ")" {
                    flush()
                    result.tokens.append(.close)
                } else if c == "<" || c == ">" {
                    if hasWord, value.allSatisfy(\.isNumber) {
                        raw = ""
                        value = ""
                        hasWord = false
                    }
                    flush()
                    if result.tokens.last != .redirect { result.tokens.append(.redirect) }
                } else {
                    raw.append(c)
                    value.append(c)
                    hasWord = true
                }
            }
            i += 1
        }
        if hasWord {
            result.current = LexedWord(raw: raw, value: value, quote: quote)
        }
        return result
    }

    /// Words of the innermost command at the cursor.
    public static func lex(_ line: String) -> LexedLine {
        let result = tokenize(line)
        var stack: [[String]] = [[]]
        var redirect = false
        var redirectStack: [Bool] = []
        for token in result.tokens {
            switch token {
            case .word(let word):
                if redirect { redirect = false } else { stack[stack.count - 1].append(word) }
            case .separator:
                stack[stack.count - 1] = []
                redirect = false
            case .open:
                stack.append([])
                redirectStack.append(redirect)
                redirect = false
            case .close:
                if stack.count > 1 { stack.removeLast() }
                redirect = redirectStack.popLast() ?? false
            case .redirect:
                redirect = true
            }
        }
        var words = stripWrappers(stack[stack.count - 1])
        var current = result.current ?? .empty
        // `VAR=value` in command position: complete the value as a path.
        if words.isEmpty, isAssignment(current.value), let eq = current.raw.firstIndex(of: "=") {
            let rawValue = String(current.raw[current.raw.index(after: eq)...])
            current = LexedWord(
                raw: rawValue, value: String(current.value.drop(while: { $0 != "=" }).dropFirst()),
                quote: current.quote)
            redirect = true
        }
        if result.inComment { words = [] }
        return LexedLine(
            words: words, current: current, expectsRedirectTarget: redirect, inComment: result.inComment)
    }

    /// Every simple command in a line, with wrappers removed. Used by the safety check.
    public static func commands(in line: String) -> [[String]] {
        let result = tokenize(line)
        var tokens = result.tokens
        if let current = result.current { tokens.append(.word(current.value)) }
        var commands: [[String]] = [[]]
        for token in tokens {
            switch token {
            case .word(let word): commands[commands.count - 1].append(word)
            case .separator, .open, .close: commands.append([])
            case .redirect: break
            }
        }
        var all = commands.map(stripWrappers).filter { !$0.isEmpty }
        // `sh -c "..."` and `ssh host "..."` carry another command line.
        for command in all {
            let name = (command[0] as NSString).lastPathComponent
            if ["sh", "bash", "zsh", "fish", "ssh", "eval", "watch"].contains(name), line.count < 2000 {
                for word in command.dropFirst() where word.contains(" ") && word.count < line.count {
                    all += Self.commands(in: word)
                }
            }
        }
        return all
    }

    private static func isAssignment(_ word: String) -> Bool {
        guard let eq = word.firstIndex(of: "="), eq != word.startIndex else { return false }
        let name = word[..<eq]
        return name.first?.isNumber == false && name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") }
    }

    private static let wrappers: [String: Set<String>] = [
        // Command name to the flags that take a separate value.
        "sudo": ["-u", "-g", "-h", "-p", "-C", "-D", "-r", "-t", "-U"],
        "doas": ["-u", "-C"],
        "env": ["-u", "-C"],
        "nohup": [], "time": [], "command": [], "exec": [], "builtin": [], "then": [], "do": [], "else": [],
        "xargs": ["-I", "-n", "-P", "-d", "-L", "-s", "-E"],
        "nice": ["-n"],
        "timeout": ["-s", "-k"],
    ]

    private static func stripWrappers(_ input: [String]) -> [String] {
        var words = input[...]
        while let first = words.first {
            if isAssignment(first) {
                words = words.dropFirst()
                continue
            }
            guard let valueFlags = wrappers[first] else { break }
            words = words.dropFirst()
            while let flag = words.first, flag.hasPrefix("-") {
                words = words.dropFirst()
                if valueFlags.contains(flag) { words = words.dropFirst() }
            }
            if first == "timeout" { words = words.dropFirst() }
        }
        return Array(words)
    }
}
