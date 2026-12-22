import Crypto
import Foundation

/// The key types the SSH library can sign with.
public enum SSHKeyType: String, Codable, Sendable {
    case ed25519 = "ssh-ed25519"
    case p256 = "ecdsa-sha2-nistp256"
    case p384 = "ecdsa-sha2-nistp384"
    case p521 = "ecdsa-sha2-nistp521"
}

/// A private key held in memory. Never printed: its description is redacted.
public struct SSHKeyMaterial: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public enum Storage: Sendable {
        /// The 32 byte seed.
        case ed25519(Data)
        /// The private scalar.
        case p256(Data)
        case p384(Data)
        case p521(Data)
        /// The opaque blob of a Secure Enclave key. The private key never leaves the chip.
        case secureEnclaveP256(blob: Data, publicKeyX963: Data)
    }

    public let storage: Storage

    public init(storage: Storage) {
        self.storage = storage
    }

    public var description: String { "SSHKeyMaterial(\(type.rawValue), redacted)" }
    public var debugDescription: String { description }

    public var type: SSHKeyType {
        switch storage {
        case .ed25519: .ed25519
        case .p256, .secureEnclaveP256: .p256
        case .p384: .p384
        case .p521: .p521
        }
    }

    public static func generateEd25519() -> SSHKeyMaterial {
        SSHKeyMaterial(storage: .ed25519(Curve25519.Signing.PrivateKey().rawRepresentation))
    }

    /// The `authorized_keys` form of the public key.
    public func publicKeyLine(comment: String = "") throws -> String {
        var blob = SSHWire()
        blob.string(type.rawValue)
        switch storage {
        case .ed25519(let seed):
            blob.string(try Curve25519.Signing.PrivateKey(rawRepresentation: seed).publicKey.rawRepresentation)
        case .p256(let scalar):
            blob.string("nistp256")
            blob.string(try P256.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation)
        case .p384(let scalar):
            blob.string("nistp384")
            blob.string(try P384.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation)
        case .p521(let scalar):
            blob.string("nistp521")
            blob.string(try P521.Signing.PrivateKey(rawRepresentation: scalar).publicKey.x963Representation)
        case .secureEnclaveP256(_, let publicKey):
            blob.string("nistp256")
            blob.string(publicKey)
        }
        let safe = Self.sanitizedComment(comment)
        let line = "\(type.rawValue) \(blob.data.base64EncodedString())"
        return safe.isEmpty ? line : "\(line) \(safe)"
    }

    /// Comments end up inside a single quoted shell string, so only plain characters stay.
    public static func sanitizedComment(_ raw: String) -> String {
        String(raw.map { $0.isASCII && ($0.isLetter || $0.isNumber || "-_.@".contains($0)) ? $0 : "-" }.prefix(64))
    }

    /// A one line command that appends the public key to `authorized_keys` on the server.
    public static func installCommand(publicKeyLine: String) -> String {
        let line = publicKeyLine.replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\n", with: "")
        return "mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '\(line)' >> ~/.ssh/authorized_keys"
            + " && chmod 600 ~/.ssh/authorized_keys"
    }
}

public enum KeyImportError: Error, Equatable, Sendable {
    case passphraseProtected
    case rsaUnsupported
    case unsupportedType(String)
    case publicKeyGiven
    case notAPrivateKey
    case corrupt

    public var message: String {
        switch self {
        case .passphraseProtected:
            "This key is protected by a passphrase, which Totominal can't open. Generate a new key in Totominal, or import a copy without a passphrase."
        case .rsaUnsupported:
            "RSA keys aren't supported. Generate an Ed25519 key in Totominal and add it to your server."
        case .unsupportedType(let type):
            "Keys of type “\(type)” aren't supported. Use Ed25519 or ECDSA."
        case .publicKeyGiven:
            "That is a public key. Paste the private key file, which begins with “-----BEGIN OPENSSH PRIVATE KEY-----”."
        case .notAPrivateKey:
            "That doesn't look like a private key. It should begin with “-----BEGIN OPENSSH PRIVATE KEY-----”."
        case .corrupt:
            "The key file is damaged or incomplete."
        }
    }
}

/// Parses unencrypted `openssh-key-v1` private key files.
public enum OpenSSHKeyParser {
    public static func parse(_ text: String) throws(KeyImportError) -> (key: SSHKeyMaterial, comment: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("ssh-") || trimmed.hasPrefix("ecdsa-") { throw .publicKeyGiven }
        if trimmed.contains("BEGIN RSA PRIVATE KEY") { throw .rsaUnsupported }
        if trimmed.contains("BEGIN ENCRYPTED PRIVATE KEY") || trimmed.contains("Proc-Type: 4,ENCRYPTED") {
            throw .passphraseProtected
        }
        let begin = "-----BEGIN OPENSSH PRIVATE KEY-----"
        let end = "-----END OPENSSH PRIVATE KEY-----"
        guard let b = trimmed.range(of: begin), let e = trimmed.range(of: end), b.upperBound <= e.lowerBound else {
            throw .notAPrivateKey
        }
        let body = trimmed[b.upperBound..<e.lowerBound].filter { !$0.isWhitespace }
        guard let data = Data(base64Encoded: String(body)) else { throw .corrupt }
        var reader = SSHReader(data: data)
        guard reader.bytes(15) == Data("openssh-key-v1\0".utf8),
              let cipher = reader.string(), let kdf = reader.string(), reader.data() != nil,
              let count = reader.uint32(), count == 1, let publicBlob = reader.data(),
              let privateBlob = reader.data()
        else { throw .corrupt }
        var publicReader = SSHReader(data: publicBlob)
        let publicType = publicReader.string() ?? ""
        if publicType == "ssh-rsa" { throw .rsaUnsupported }
        if cipher != "none" || kdf != "none" { throw .passphraseProtected }

        var p = SSHReader(data: privateBlob)
        guard let check1 = p.uint32(), let check2 = p.uint32(), check1 == check2, let type = p.string() else {
            throw .corrupt
        }
        guard let keyType = SSHKeyType(rawValue: type) else { throw .unsupportedType(type) }
        let storage: SSHKeyMaterial.Storage
        switch keyType {
        case .ed25519:
            guard p.data() != nil, let secret = p.data(), secret.count == 64 else { throw .corrupt }
            storage = .ed25519(Data(secret.prefix(32)))
        case .p256, .p384, .p521:
            guard p.string() != nil, p.data() != nil, let scalar = p.data() else { throw .corrupt }
            let size = keyType == .p256 ? 32 : keyType == .p384 ? 48 : 66
            var raw = Data(scalar.drop(while: { $0 == 0 }))
            guard raw.count <= size else { throw .corrupt }
            raw = Data(repeating: 0, count: size - raw.count) + raw
            storage = keyType == .p256 ? .p256(raw) : keyType == .p384 ? .p384(raw) : .p521(raw)
        }
        let comment = p.string() ?? ""
        let material = SSHKeyMaterial(storage: storage)
        // A scalar that CryptoKit refuses means the file is damaged.
        do { _ = try material.publicKeyLine() } catch { throw .corrupt }
        return (material, comment)
    }
}

struct SSHWire {
    var data = Data()

    mutating func uint32(_ value: UInt32) {
        withUnsafeBytes(of: value.bigEndian) { data.append(contentsOf: $0) }
    }

    mutating func string(_ value: Data) {
        uint32(UInt32(value.count))
        data.append(value)
    }

    mutating func string(_ value: String) {
        string(Data(value.utf8))
    }
}

struct SSHReader {
    private let buffer: [UInt8]
    private var offset = 0

    init(data: Data) {
        buffer = [UInt8](data)
    }

    mutating func bytes(_ count: Int) -> Data? {
        guard count >= 0, buffer.count - offset >= count else { return nil }
        defer { offset += count }
        return Data(buffer[offset..<offset + count])
    }

    mutating func uint32() -> UInt32? {
        bytes(4).map { $0.reduce(0) { $0 << 8 | UInt32($1) } }
    }

    mutating func data() -> Data? {
        uint32().flatMap { bytes(Int($0)) }
    }

    mutating func string() -> String? {
        data().flatMap { String(data: $0, encoding: .utf8) }
    }
}
