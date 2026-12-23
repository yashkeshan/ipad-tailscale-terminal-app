import Foundation

public struct HistoryEntry: Codable, Equatable, Sendable {
    public var command: String
    public var count: Int
    public var lastUsed: Date
    /// How often the line was run in each folder.
    public var directories: [String: Int]
    /// How often the line followed each previous command.
    public var after: [String: Int]
    /// Set for a line the user asked not to see again. It holds no counts.
    public var blocked: Bool?

    /// The most folders, or previous commands, kept for one line.
    public static let maximumPlaces = 8

    public init(
        command: String, count: Int, lastUsed: Date,
        directories: [String: Int] = [:], after: [String: Int] = [:], blocked: Bool? = nil
    ) {
        self.command = command
        self.count = count
        self.lastUsed = lastUsed
        self.directories = directories
        self.after = after
        self.blocked = blocked
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            command: try c.decode(String.self, forKey: .command),
            count: c.value(.count, or: 1),
            lastUsed: c.value(.lastUsed, or: Date(timeIntervalSinceReferenceDate: 0)),
            directories: c.value(.directories, or: [:]),
            after: c.value(.after, or: [:]),
            blocked: c.value(.blocked, or: nil))
    }

    /// Adds one to a count, dropping the weakest entry to make room.
    static func bump(_ counts: inout [String: Int], _ key: String) {
        if counts[key] == nil, counts.count >= maximumPlaces,
           let weakest = counts.min(by: { ($0.value, $0.key) < ($1.value, $1.key) }) {
            counts[weakest.key] = nil
        }
        counts[key, default: 0] += 1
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

    /// Returns the line as it was stored, or nil if it may not be written down.
    /// `directory` and `previous` are left out on their own when they may not be.
    @discardableResult
    public func record(
        _ line: String, host: String, at date: Date = Date(), directory: String? = nil, after previous: String? = nil
    ) -> String? {
        let command = Self.trimmed(line)
        guard Self.isStorable(command) else { return nil }
        lock.lock()
        defer { lock.unlock() }
        var entries = hosts[host] ?? []
        var entry = HistoryEntry(command: command, count: 0, lastUsed: date)
        let index = entries.firstIndex { $0.command == command }
        if let index { entry = entries[index] }
        // A blocked line stays blocked however often it is run.
        if entry.blocked == true { return command }
        entry.count += 1
        entry.lastUsed = date
        if let directory, Self.isStorable(directory) {
            HistoryEntry.bump(&entry.directories, directory)
        }
        if let previous, Self.isStorable(previous), !entries.contains(where: { $0.command == previous && $0.blocked == true }) {
            HistoryEntry.bump(&entry.after, previous)
        }
        if let index { entries[index] = entry } else { entries.append(entry) }
        hosts[host] = Self.bounded(entries)
        write()
        return command
    }

    /// Removes a line from the host's history and never offers it again, until the history
    /// is cleared.
    public func block(_ line: String, host: String) {
        let command = Self.trimmed(line)
        // Only what could be in history can be blocked, so nothing secret is written here.
        guard Self.isStorable(command) else { return }
        lock.lock()
        defer { lock.unlock() }
        var entries = hosts[host] ?? []
        entries.removeAll { $0.command == command }
        for index in entries.indices { entries[index].after[command] = nil }
        entries.append(HistoryEntry(command: command, count: 0, lastUsed: Date(), blocked: true))
        hosts[host] = Self.bounded(entries)
        write()
    }

    private static func trimmed(_ line: String) -> String {
        var command = line
        while command.last == " " { command.removeLast() }
        return command
    }

    /// Keeps the most recently used lines. Blocked lines don't take their places.
    private static func bounded(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        guard entries.count > maximumEntriesPerHost else { return entries }
        var used = entries.filter { $0.blocked != true }
        var blocked = entries.filter { $0.blocked == true }
        if used.count > maximumEntriesPerHost {
            used.sort { $0.lastUsed > $1.lastUsed }
            used.removeLast(used.count - maximumEntriesPerHost)
        }
        if blocked.count > maximumEntriesPerHost {
            blocked.removeFirst(blocked.count - maximumEntriesPerHost)
        }
        return used + blocked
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
            let kept = Set(entries.filter { $0.blocked == true }.map(\.command))
            let new = recent.filter { !kept.contains($0.command) }
            entries.removeAll { old in new.contains { $0.command == old.command } }
            hosts[host] = entries + new
        }
        for (host, entries) in saved where hosts[host] == nil {
            hosts[host] = entries
        }
        write()
    }

    public func entries(host: String) -> [HistoryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return (hosts[host] ?? []).filter { $0.blocked != true }
    }

    /// Lines the user asked not to see again.
    public func blocked(host: String) -> Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set((hosts[host] ?? []).filter { $0.blocked == true }.map(\.command))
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
