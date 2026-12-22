import Foundation

public enum JSONFileError: LocalizedError, Sendable {
    case unreadable
    case damaged

    public var errorDescription: String? {
        switch self {
        case .unreadable: "Saved data can't be read yet, so it wasn't changed. Unlock this device and try again."
        case .damaged: "Saved data is damaged, so it wasn't changed."
        }
    }
}

/// What loading found wrong with a file.
public enum LoadProblem: Equatable, Sendable {
    /// Nothing in the file could be read.
    case damaged
    /// Some entries could not be read. The rest were loaded.
    case partly
}

/// Reads and writes one Codable value as a JSON file.
///
/// A file that exists but can't be read, for example before the device's first unlock,
/// is never written over: saving fails until it has been loaded. A file holding anything
/// that loading didn't keep is copied aside before the first save replaces it.
public final class JSONFile<Value: Codable & Sendable>: @unchecked Sendable {
    public let url: URL
    private let keepsDamagedFile: Bool
    private let lock = NSLock()
    private var unreadable = false
    private var damagedInPlace = false
    private var found: LoadProblem?
    private var original: Data?

    /// - Parameter keepsDamagedFile: leave a file that can't be decoded where it is and
    ///   refuse to save until `discardDamaged()` is called.
    public init(url: URL, keepsDamagedFile: Bool = false) {
        self.url = url
        self.keepsDamagedFile = keepsDamagedFile
    }

    /// True when the last load found a file that it could not read.
    public var isUnreadable: Bool { locked { unreadable } }

    /// True while a damaged file is being kept in place.
    public var isDamaged: Bool { locked { damagedInPlace } }

    /// The worst thing any load found wrong.
    public var problem: LoadProblem? { locked { found } }

    /// Returns nil when there is nothing to load. `isUnreadable` tells a missing file from
    /// one that couldn't be read. A corrupt file is moved aside, not overwritten.
    public func load() -> Value? {
        lock.lock()
        defer { lock.unlock() }
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            unreadable = FileManager.default.fileExists(atPath: url.path)
            return nil
        }
        unreadable = false
        let dropped = DroppedEntries()
        let decoder = JSONDecoder()
        decoder.userInfo[DroppedEntries.key] = dropped
        do {
            let value = try decoder.decode(Value.self, from: data)
            damagedInPlace = false
            if dropped.count > 0, found == nil { found = .partly }
            original = Self.keepsEverything(of: data, in: value) ? nil : data
            return value
        } catch {
            found = .damaged
            if keepsDamagedFile {
                damagedInPlace = true
            } else if (try? FileManager.default.moveItem(at: url, to: freeName("corrupt"))) == nil {
                original = data
            }
            return nil
        }
    }

    public func save(_ value: Value) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !unreadable else { throw JSONFileError.unreadable }
        guard !damagedInPlace else { throw JSONFileError.damaged }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let original {
            try keepCopy(of: original)
            self.original = nil
        }
        try Self.encode(value).write(to: url, options: .atomic)
    }

    /// Deletes the copies kept aside, for data the user has asked to be rid of.
    public func removeCopies() {
        lock.lock()
        defer { lock.unlock() }
        original = nil
        let folder = url.deletingLastPathComponent()
        let prefixes = ["backup", "corrupt"].map { "\(url.lastPathComponent).\($0)" }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where prefixes.contains(where: name.hasPrefix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Moves a damaged file aside, so that saving works again.
    public func discardDamaged() throws {
        lock.lock()
        defer { lock.unlock() }
        guard damagedInPlace else { return }
        try FileManager.default.moveItem(at: url, to: freeName("corrupt"))
        damagedInPlace = false
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    private static func encode(_ value: Value) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    private static func keepsEverything(of data: Data, in value: Value) -> Bool {
        let decoder = JSONDecoder()
        guard let before = try? decoder.decode(JSONValue.self, from: data),
              let written = try? encode(value),
              let after = try? decoder.decode(JSONValue.self, from: written) else { return false }
        return before.isKept(in: after)
    }

    /// The first of `name.ext`, `name.ext-2`, … that isn't taken. Earlier copies stay.
    private func freeName(_ suffix: String) -> URL {
        var candidate = url.appendingPathExtension(suffix)
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = url.appendingPathExtension("\(suffix)-\(number)")
            number += 1
        }
        return candidate
    }

    private func keepCopy(of data: Data) throws {
        var candidate = url.appendingPathExtension("backup")
        var number = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            if (try? Data(contentsOf: candidate)) == data { return }
            candidate = url.appendingPathExtension("backup-\(number)")
            number += 1
        }
        try data.write(to: candidate, options: .atomic)
    }
}

/// Counts the entries a load had to leave out.
final class DroppedEntries: @unchecked Sendable {
    static let key = CodingUserInfoKey(rawValue: "totominal.dropped")!
    var count = 0
}

/// A list that loads entry by entry, so one bad entry doesn't lose the others.
public struct Entries<Element: Codable & Sendable>: Codable, Sendable {
    public var elements: [Element]

    public init(_ elements: [Element]) {
        self.elements = elements
    }

    private struct Attempt: Decodable {
        let element: Element?

        init(from decoder: any Decoder) throws {
            element = try? Element(from: decoder)
        }
    }

    public init(from decoder: any Decoder) throws {
        let attempts = try [Attempt](from: decoder)
        elements = attempts.compactMap(\.element)
        (decoder.userInfo[DroppedEntries.key] as? DroppedEntries)?.count += attempts.count - elements.count
    }

    public func encode(to encoder: any Encoder) throws {
        try elements.encode(to: encoder)
    }
}

/// Any JSON, to tell whether rewriting a file would lose something.
private enum JSONValue: Decodable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let value = try decoder.singleValueContainer()
        if value.decodeNil() {
            self = .null
        } else if let bool = try? value.decode(Bool.self) {
            self = .bool(bool)
        } else if let number = try? value.decode(Double.self) {
            self = .number(number)
        } else if let string = try? value.decode(String.self) {
            self = .string(string)
        } else if let array = try? value.decode([JSONValue].self) {
            self = .array(array)
        } else {
            self = .object(try value.decode([String: JSONValue].self))
        }
    }

    /// True when `other` has everything this has. It may have more, such as new defaults.
    func isKept(in other: JSONValue) -> Bool {
        switch (self, other) {
        case (.object(let a), .object(let b)):
            a.allSatisfy { key, value in value == .null || b[key].map(value.isKept) == true }
        case (.array(let a), .array(let b)):
            a.count == b.count && zip(a, b).allSatisfy { $0.isKept(in: $1) }
        default:
            self == other
        }
    }
}

extension KeyedDecodingContainer {
    /// The stored value, or the fallback when it is missing or can't be understood.
    func value<T: Decodable>(_ key: Key, or fallback: T) -> T {
        ((try? decodeIfPresent(T.self, forKey: key)) ?? nil) ?? fallback
    }
}

/// Notices the first launch of a fresh install. iOS keeps Keychain items when an app is
/// deleted, so the app clears them then.
public enum InstallMarker {
    public static let fileName = "installed"

    /// True once: when there is neither a marker nor any data. It looks only at whether
    /// files exist, which works while the device is locked, never at their contents.
    public static func claimFreshInstall(folder: URL, dataFiles: [String]) -> Bool {
        let manager = FileManager.default
        let marker = folder.appendingPathComponent(fileName)
        if manager.fileExists(atPath: marker.path) { return false }
        let hasData = dataFiles.contains { manager.fileExists(atPath: folder.appendingPathComponent($0).path) }
        try? manager.createDirectory(at: folder, withIntermediateDirectories: true)
        manager.createFile(atPath: marker.path, contents: Data())
        return !hasData
    }
}
