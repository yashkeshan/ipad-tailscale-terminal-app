import Foundation

/// A command the user chose to keep.
public struct PinnedCommand: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var command: String

    public init(id: UUID = UUID(), command: String) {
        self.id = id
        self.command = command
    }
}

public enum PinProblem: Error, Equatable, Sendable {
    case unsafe, secret, destructive, full, notSaved

    public var message: String {
        switch self {
        case .unsafe: "Only a single line of ordinary text can be pinned."
        case .secret: "It looks like it contains a password or token, so it isn't pinned."
        case .destructive: "Commands that can delete data or stop things aren't pinned."
        case .full: "You have as many pinned commands as fit. Unpin one first."
        case .notSaved: "The pinned commands couldn't be saved."
        }
    }
}

/// The pinned commands, the same for every computer. Clearing history leaves them.
public final class PinnedStore: @unchecked Sendable {
    public static let maximum = 200

    private let lock = NSLock()
    private var items: [PinnedCommand]
    private let file: JSONFile<Entries<PinnedCommand>>?

    public init(url: URL? = nil) {
        file = url.map { JSONFile(url: $0) }
        items = Self.acceptable(file?.load()?.elements ?? [])
    }

    public var loadProblem: LoadProblem? { file?.problem }
    public var isUnreadable: Bool { file?.isUnreadable == true }

    public var commands: [PinnedCommand] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }

    /// Why a line can't be pinned, or nil.
    public static func problem(with command: String) -> PinProblem? {
        if SecretDetector.looksSecret(command) { return .secret }
        if !AssistantFilter.isShowable(command) || command.first?.isWhitespace == true { return .unsafe }
        if DestructiveClassifier.isDestructive(command) { return .destructive }
        return nil
    }

    /// Pinning what is already pinned changes nothing.
    @discardableResult
    public func pin(_ line: String) -> PinProblem? {
        // Trailing spaces only. Anything else odd is refused, not repaired.
        var command = line
        while command.last == " " { command.removeLast() }
        if let problem = Self.problem(with: command) { return problem }
        lock.lock()
        defer { lock.unlock() }
        if items.contains(where: { $0.command == command }) { return nil }
        guard items.count < Self.maximum else { return .full }
        return replace(with: items + [PinnedCommand(command: command)])
    }

    @discardableResult
    public func unpin(_ command: String) -> PinProblem? {
        lock.lock()
        defer { lock.unlock() }
        return replace(with: items.filter { $0.command != command })
    }

    public func reloadIfUnreadable() {
        lock.lock()
        defer { lock.unlock() }
        guard let file, file.isUnreadable, let saved = file.load() else { return }
        items = Self.acceptable(saved.elements)
    }

    private func replace(with updated: [PinnedCommand]) -> PinProblem? {
        do {
            try file?.save(Entries(updated))
        } catch {
            return .notSaved
        }
        items = updated
        return nil
    }

    /// A file can be edited or damaged, so it gets the same checks as a new pin.
    private static func acceptable(_ saved: [PinnedCommand]) -> [PinnedCommand] {
        var seen: Set<String> = []
        return Array(saved.filter { problem(with: $0.command) == nil && seen.insert($0.command).inserted }.prefix(maximum))
    }
}
