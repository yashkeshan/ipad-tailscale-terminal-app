import Foundation

public struct HistoryEntry: Codable, Equatable, Sendable {
    public var command: String
    public var count: Int
    public var lastUsed: Date

    public init(command: String, count: Int, lastUsed: Date) {
        self.command = command
        self.count = count
        self.lastUsed = lastUsed
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            command: try c.decode(String.self, forKey: .command),
            count: c.value(.count, or: 1),
            lastUsed: c.value(.lastUsed, or: Date(timeIntervalSinceReferenceDate: 0)))
    }

    /// Frequency discounted by age.
    public func score(now: Date) -> Double {
        let days = max(0, now.timeIntervalSince(lastUsed)) / 86_400
        return Double(count) / (1 + days / 7)
    }
}

/// Command history kept separately for each host.
public final class HistoryStore: @unchecked Sendable {
    public static let maximumEntriesPerHost = 1000
    public static let maximumCommandLength = 1000

    private let lock = NSLock()
    private var hosts: [String: [HistoryEntry]]
    private let file: JSONFile<[String: Entries<HistoryEntry>]>?

    public init(url: URL? = nil) {
        file = url.map { JSONFile(url: $0) }
        hosts = file?.load()?.mapValues(\.elements) ?? [:]
    }

    public var loadProblem: LoadProblem? { file?.problem }

    /// Whether a line may be written down at all.
    public static func isStorable(_ line: String) -> Bool {
        guard !line.isEmpty, line.count <= maximumCommandLength,
              line.first?.isWhitespace == false,
              ShellText.isSafeCandidate(line),
              !SecretDetector.looksSecret(line),
              !DestructiveClassifier.isDestructive(line)
        else { return false }
        return true
    }

    public func record(_ line: String, host: String, at date: Date = Date()) {
        var command = line
        while command.last == " " { command.removeLast() }
        guard Self.isStorable(command) else { return }
        lock.lock()
        defer { lock.unlock() }
        var entries = hosts[host] ?? []
        if let index = entries.firstIndex(where: { $0.command == command }) {
            entries[index].count += 1
            entries[index].lastUsed = date
        } else {
            entries.append(HistoryEntry(command: command, count: 1, lastUsed: date))
        }
        if entries.count > Self.maximumEntriesPerHost {
            entries.sort { $0.lastUsed > $1.lastUsed }
            entries.removeLast(entries.count - Self.maximumEntriesPerHost)
        }
        hosts[host] = entries
        write()
    }

    private func write() {
        try? file?.save(hosts.mapValues { Entries($0) })
    }

    /// Loads again after a failed load, keeping what was run since.
    public func reloadIfUnreadable() {
        lock.lock()
        defer { lock.unlock() }
        guard let file, file.isUnreadable, let saved = file.load()?.mapValues(\.elements) else { return }
        for (host, recent) in hosts {
            var entries = saved[host] ?? []
            entries.removeAll { old in recent.contains { $0.command == old.command } }
            hosts[host] = entries + recent
        }
        for (host, entries) in saved where hosts[host] == nil {
            hosts[host] = entries
        }
        write()
    }

    public func entries(host: String) -> [HistoryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return hosts[host] ?? []
    }

    public func clear(host: String? = nil) {
        lock.lock()
        defer { lock.unlock() }
        if let host { hosts[host] = nil } else { hosts = [:] }
        // Copies kept aside hold commands too.
        file?.removeCopies()
        write()
    }
}
