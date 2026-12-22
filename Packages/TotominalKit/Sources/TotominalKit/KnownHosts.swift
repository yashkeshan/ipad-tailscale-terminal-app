import Crypto
import Foundation

/// The OpenSSH style SHA-256 fingerprint of a public key line.
public func sshFingerprint(ofPublicKeyLine line: String) -> String? {
    let parts = line.split(separator: " ", omittingEmptySubsequences: true)
    guard parts.count >= 2, let blob = Data(base64Encoded: String(parts[1])) else { return nil }
    let digest = Data(SHA256.hash(data: blob)).base64EncodedString()
    return "SHA256:" + digest.replacingOccurrences(of: "=", with: "")
}

/// What the app knows about a server's host key.
public enum HostKeyVerdict: Equatable, Sendable {
    case trusted
    /// Never seen. The user decides after seeing the fingerprint.
    case unknown(fingerprint: String)
    /// Differs from the saved key. The connection must be blocked.
    case changed(oldFingerprint: String, newFingerprint: String)
    /// The saved keys can't be read yet, so nothing can be checked. Block, don't ask.
    case unavailable
    /// The saved keys are damaged. Block until the user starts over.
    case damaged
}

/// Saved host keys, keyed by host and port. Safe to use from any thread.
public final class KnownHosts: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String: String]
    private let file: JSONFile<[String: String]>?

    /// - Parameter url: where to persist. Nil keeps entries in memory.
    public init(url: URL? = nil) {
        file = url.map { JSONFile(url: $0, keepsDamagedFile: true) }
        entries = file?.load() ?? [:]
    }

    public static func key(host: String, port: Int) -> String {
        "[\(HostProfile.normalizedHostname(host).lowercased())]:\(port)"
    }

    public func verdict(host: String, port: Int, publicKey: String) -> HostKeyVerdict {
        let offered = Self.canonical(publicKey)
        let fingerprint = sshFingerprint(ofPublicKeyLine: offered) ?? "unreadable"
        reloadIfUnreadable()
        lock.lock()
        defer { lock.unlock() }
        if file?.isUnreadable == true { return .unavailable }
        if file?.isDamaged == true { return .damaged }
        guard let saved = entries[Self.key(host: host, port: port)] else {
            return .unknown(fingerprint: fingerprint)
        }
        if saved == offered { return .trusted }
        return .changed(
            oldFingerprint: sshFingerprint(ofPublicKeyLine: saved) ?? "unreadable",
            newFingerprint: fingerprint)
    }

    public func trust(host: String, port: Int, publicKey: String) {
        update { $0[Self.key(host: host, port: port)] = Self.canonical(publicKey) }
    }

    public func forget(host: String, port: Int) {
        update { $0[Self.key(host: host, port: port)] = nil }
    }

    /// Loads again after a failed load, keeping anything added since.
    public func reloadIfUnreadable() {
        lock.lock()
        defer { lock.unlock() }
        guard let file, file.isUnreadable else { return }
        if let saved = file.load() {
            entries = saved.merging(entries) { old, _ in old }
        }
    }

    public var isDamaged: Bool { file?.isDamaged == true }

    /// Moves a damaged file aside. Every computer is then asked about again.
    public func startOver() {
        lock.lock()
        defer { lock.unlock() }
        guard (try? file?.discardDamaged()) != nil else { return }
        entries = [:]
    }

    public var all: [(hostAndPort: String, fingerprint: String)] {
        lock.lock()
        defer { lock.unlock() }
        return entries.sorted { $0.key < $1.key }
            .map { ($0.key, sshFingerprint(ofPublicKeyLine: $0.value) ?? "unreadable") }
    }

    public func forget(entry: String) {
        update { $0[entry] = nil }
    }

    private func update(_ body: (inout [String: String]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        guard file?.isDamaged != true else { return }
        body(&entries)
        try? file?.save(entries)
    }

    private static func canonical(_ line: String) -> String {
        line.split(separator: " ", omittingEmptySubsequences: true).prefix(2).joined(separator: " ")
    }
}
