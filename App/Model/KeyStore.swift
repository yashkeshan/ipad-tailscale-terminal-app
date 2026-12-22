import TotominalKit
import CryptoKit
import Foundation
import Observation

/// What the app shows about a key. The private half is in the Keychain.
struct SavedKey: Codable, Identifiable, Hashable, Sendable {
    var id: UUID
    var name: String
    var type: SSHKeyType
    var publicKey: String
    var inSecureEnclave: Bool
}

enum KeyStoreError: LocalizedError {
    case couldNotSave
    case enclaveUnavailable

    var errorDescription: String? {
        switch self {
        case .couldNotSave: "The key couldn't be saved to the Keychain."
        case .enclaveUnavailable: "This device has no Secure Enclave."
        }
    }
}

@MainActor
@Observable
final class KeyStore {
    private(set) var keys: [SavedKey]
    @ObservationIgnored private let file: JSONFile<[SavedKey]>
    @ObservationIgnored private let keychain: Keychain

    private struct Stored: Codable {
        var kind: String
        var data: Data
        var publicKey: Data?
    }

    init(folder: URL, keychain: Keychain) {
        file = JSONFile(url: folder.appendingPathComponent("keys.json"))
        keys = file.load() ?? []
        self.keychain = keychain
    }

    var enclaveAvailable: Bool { SecureEnclave.isAvailable }

    func generate(name: String) throws -> SavedKey {
        try add(.generateEd25519(), name: name, inSecureEnclave: false)
    }

    func generateInSecureEnclave(name: String) throws -> SavedKey {
        guard SecureEnclave.isAvailable else { throw KeyStoreError.enclaveUnavailable }
        let key = try SecureEnclave.P256.Signing.PrivateKey()
        let material = SSHKeyMaterial(storage: .secureEnclaveP256(
            blob: key.dataRepresentation, publicKeyX963: key.publicKey.x963Representation))
        return try add(material, name: name, inSecureEnclave: true)
    }

    func importKey(_ text: String, name: String) throws -> SavedKey {
        let parsed = try OpenSSHKeyParser.parse(text)
        let title = name.isEmpty ? (parsed.comment.isEmpty ? "Imported key" : parsed.comment) : name
        return try add(parsed.key, name: title, inSecureEnclave: false)
    }

    private func add(_ material: SSHKeyMaterial, name: String, inSecureEnclave: Bool) throws -> SavedKey {
        let id = UUID()
        let stored: Stored
        switch material.storage {
        case .ed25519(let data): stored = Stored(kind: "ed25519", data: data)
        case .p256(let data): stored = Stored(kind: "p256", data: data)
        case .p384(let data): stored = Stored(kind: "p384", data: data)
        case .p521(let data): stored = Stored(kind: "p521", data: data)
        case .secureEnclaveP256(let blob, let publicKey):
            stored = Stored(kind: "enclave", data: blob, publicKey: publicKey)
        }
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? "Key" : name
        let key = SavedKey(
            id: id, name: title, type: material.type,
            publicKey: try material.publicKeyLine(comment: title), inSecureEnclave: inSecureEnclave)
        guard keychain.set(try JSONEncoder().encode(stored), account: account(id)) else {
            throw KeyStoreError.couldNotSave
        }
        do {
            try file.save(keys + [key])
        } catch {
            keychain.remove(account: account(id))
            throw error
        }
        keys.append(key)
        return key
    }

    func material(id: UUID) -> SSHKeyMaterial? {
        guard let data = keychain.data(account: account(id)),
              let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return nil }
        let storage: SSHKeyMaterial.Storage
        switch stored.kind {
        case "ed25519": storage = .ed25519(stored.data)
        case "p256": storage = .p256(stored.data)
        case "p384": storage = .p384(stored.data)
        case "p521": storage = .p521(stored.data)
        case "enclave":
            guard let publicKey = stored.publicKey else { return nil }
            storage = .secureEnclaveP256(blob: stored.data, publicKeyX963: publicKey)
        default: return nil
        }
        return SSHKeyMaterial(storage: storage)
    }

    func delete(_ id: UUID) {
        let remaining = keys.filter { $0.id != id }
        guard (try? file.save(remaining)) != nil else { return }
        keys = remaining
        keychain.remove(account: account(id))
    }

    var isUnreadable: Bool { file.isUnreadable }

    func reloadIfUnreadable() {
        if file.isUnreadable, let saved = file.load() { keys = saved }
    }

    private func account(_ id: UUID) -> String { "key.\(id.uuidString)" }
}
