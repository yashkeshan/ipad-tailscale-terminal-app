import Foundation

public enum JSONFileError: LocalizedError, Sendable {
    case unreadable

    public var errorDescription: String? {
        "Saved data can't be read yet, so it wasn't changed. Unlock this device and try again."
    }
}

/// Reads and writes one Codable value as a JSON file.
///
/// A file that exists but can't be read, for example before the device's first unlock,
/// is never written over: saving fails until it has been loaded.
public final class JSONFile<Value: Codable & Sendable>: @unchecked Sendable {
    public let url: URL
    private let lock = NSLock()
    private var unreadable = false

    public init(url: URL) {
        self.url = url
    }

    /// True when the last load found a file that it could not read.
    public var isUnreadable: Bool {
        lock.lock()
        defer { lock.unlock() }
        return unreadable
    }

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
        do {
            return try JSONDecoder().decode(Value.self, from: data)
        } catch {
            let backup = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            return nil
        }
    }

    public func save(_ value: Value) throws {
        lock.lock()
        defer { lock.unlock() }
        guard !unreadable else { throw JSONFileError.unreadable }
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(value).write(to: url, options: .atomic)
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
