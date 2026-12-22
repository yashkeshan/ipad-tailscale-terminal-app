import Foundation

/// What the app shows about a key. The private half is in the Keychain, under the id.
public struct SavedKey: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var type: SSHKeyType
    public var publicKey: String
    public var inSecureEnclave: Bool

    public init(id: UUID, name: String, type: SSHKeyType, publicKey: String, inSecureEnclave: Bool) {
        self.id = id
        self.name = name
        self.type = type
        self.publicKey = publicKey
        self.inSecureEnclave = inSecureEnclave
    }

    /// Only the id is required: it is how the secret is found.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let publicKey = c.value(.publicKey, or: "")
        let written = publicKey.split(separator: " ").first.flatMap { SSHKeyType(rawValue: String($0)) }
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            name: c.value(.name, or: "Key"),
            type: c.value(.type, or: written ?? .ed25519),
            publicKey: publicKey,
            inSecureEnclave: c.value(.inSecureEnclave, or: false))
    }
}
