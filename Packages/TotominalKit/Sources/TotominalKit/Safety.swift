import Foundation

/// Recognises command lines that can destroy data or stop services. Such lines are never
/// shown as ghost text and never saved to history. This is a safety net, not a sandbox.
public enum DestructiveClassifier {
    public static func isDestructive(_ line: String) -> Bool {
        if matches(line, patterns: rawPatterns) { return true }
        for segment in CommandLexer.commands(in: line) {
            if isDestructive(command: segment) { return true }
        }
        return false
    }

    private static let rawPatterns: [NSRegularExpression] = compile([
        #":\s*\(\s*\)\s*\{.*\|.*&\s*\}"#,                          // fork bomb
        #">\s*/dev/(sd|nvme|disk|rdisk|mmcblk|hd|vd)"#,            // overwrite a device
        #"\b(curl|wget)\b[^|]*\|\s*(sudo\s+)?(ba|z|da|fi)?sh\b"#,  // run a download
        #"(?i)\b(drop|truncate)\s+(table|database|schema)\b"#,
        #"(?i)\bdelete\s+from\b"#,
    ])

    private static func isDestructive(command words: [String]) -> Bool {
        guard let first = words.first else { return false }
        let name = (first as NSString).lastPathComponent
        let args = Array(words.dropFirst())
        func has(_ values: String...) -> Bool { args.contains { values.contains($0) } }
        func shortFlag(_ letter: Character) -> Bool {
            args.contains { $0.hasPrefix("-") && !$0.hasPrefix("--") && $0.contains(letter) }
        }
        let sub = args.first { !$0.hasPrefix("-") } ?? ""
        if name.hasPrefix("mkfs") { return true }
        switch name {
        case "rm", "rmdir", "unlink", "shred", "srm", "fdisk", "sfdisk", "parted", "wipefs", "mkswap",
             "blkdiscard", "truncate", "shutdown", "reboot", "halt", "poweroff", "userdel", "groupdel",
             "killall", "pkill", "dd":
            return true
        case "init", "telinit": return has("0", "6")
        case "kill": return has("-1") || (has("-9", "-KILL") && args.contains("1"))
        case "diskutil": return args.contains { $0.lowercased().hasPrefix("erase") || $0.lowercased() == "partitiondisk" }
        case "systemctl": return ["poweroff", "reboot", "halt", "stop", "disable", "mask", "kill", "isolate"].contains(sub)
        case "git":
            switch sub {
            case "push": return has("--force", "--delete", "--mirror") || shortFlag("f") || shortFlag("d")
                || args.contains { $0.hasPrefix("+") || $0.hasPrefix(":") || $0.hasPrefix("--force") }
            case "reset": return has("--hard", "--merge")
            case "clean": return has("--force") || shortFlag("f")
            case "branch": return shortFlag("D") || (has("--delete") && has("--force"))
            case "checkout": return has("--", ".") || has("--force") || shortFlag("f")
            case "restore": return !has("--staged")
            case "stash": return has("drop", "clear")
            case "filter-branch", "filter-repo", "rm": return true
            default: return false
            }
        case "docker", "podman":
            return ["rm", "rmi", "kill", "stop"].contains(sub) || has("prune", "rm", "down")
        case "kubectl": return ["delete", "drain", "replace"].contains(sub)
        case "ollama", "lms": return sub == "rm"
        case "claude": return ["rm", "purge"].contains(sub)
        case "codex": return sub == "delete"
        case "hermes", "opencode": return sub == "uninstall" || (sub.hasPrefix("session") && has("delete", "prune"))
        case "goose": return sub == "session" && has("remove")
        case "conda", "mamba": return has("remove", "uninstall")
        case "apt", "apt-get", "dnf", "yum": return ["remove", "purge", "autoremove", "erase"].contains(sub)
        case "brew": return ["uninstall", "remove", "rm", "cleanup"].contains(sub)
        case "pip", "pip3", "uv": return has("uninstall", "remove", "clean")
        case "npm", "pnpm", "yarn": return has("uninstall", "publish", "unpublish")
        case "tmux": return ["kill-server", "kill-session", "kill-pane", "kill-window"].contains(sub)
        case "crontab": return has("-r")
        case "chmod", "chown", "chgrp":
            let recursive = shortFlag("R") || has("--recursive")
            return recursive && args.contains { $0 == "/" || $0 == "~" || $0.hasPrefix("/etc") || $0.hasPrefix("/usr") || $0 == "/*" }
        case "find": return has("-delete") || (has("-exec", "-execdir") && args.contains { ($0 as NSString).lastPathComponent == "rm" })
        case "mv": return args.last == "/dev/null"
        case "rsync": return args.contains { $0.hasPrefix("--delete") || $0 == "--remove-source-files" }
        default: return false
        }
    }

    static func compile(_ patterns: [String]) -> [NSRegularExpression] {
        patterns.map { pattern in
            // The patterns are constants covered by tests.
            try! NSRegularExpression(pattern: pattern)
        }
    }

    static func matches(_ line: String, patterns: [NSRegularExpression]) -> Bool {
        let range = NSRange(line.startIndex..., in: line)
        return patterns.contains { $0.firstMatch(in: line, range: range) != nil }
    }
}

/// Recognises lines that probably contain a password, token or key.
public enum SecretDetector {
    private static let patterns = DestructiveClassifier.compile([
        #"(?i)(password|passwd|passphrase|secret|token|api[_-]?key|access[_-]?key|private[_-]?key|authkey|auth[_-]key|credential)[a-z0-9_-]*\s*[=:]\s*\S"#,
        #"(?i)--?(password|passwd|passphrase|token|secret|api-?key|auth-?key)(\s+|=)\S"#,
        #"(?i)\b(authorization|x-api-key|cookie)\s*:"#,
        #"(?i)\bbearer\s+[a-z0-9._~+/-]{8,}"#,
        #"\bsk-[A-Za-z0-9_-]{16,}"#,
        #"\b(ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{16,}"#,
        #"\bgithub_pat_[A-Za-z0-9_]{16,}"#,
        #"\bhf_[A-Za-z0-9]{16,}"#,
        #"\bAKIA[0-9A-Z]{16}\b"#,
        #"\bxox[abprs]-[A-Za-z0-9-]{8,}"#,
        #"\btskey-[A-Za-z0-9-]{8,}"#,
        #"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\."#,
        #"-----BEGIN [A-Z ]*PRIVATE KEY"#,
        #"://[^/\s:@]+:[^/\s@]+@"#,
        #"\b(sshpass\s+-p|sudo\s+-S)\b"#,
        #"\b(mysql|mariadb|mysqldump)\b.*\s-p\S"#,
        #"\bcurl\b.*(\s-u|\s--user)[\s=]*\S+:\S"#,
        #"(?i)\b(login|docker\s+login)\b.*\s-p\s+\S"#,
    ])

    public static func looksSecret(_ line: String) -> Bool {
        DestructiveClassifier.matches(line, patterns: patterns)
    }
}
