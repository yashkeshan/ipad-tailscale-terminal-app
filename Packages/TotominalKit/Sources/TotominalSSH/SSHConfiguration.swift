import TotominalKit
import Foundation

/// How to sign in. The value is never logged or described.
public enum SSHCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    /// The `none` method, used by Tailscale SSH.
    case none
    case password(String)
    case key(SSHKeyMaterial)

    public var description: String {
        switch self {
        case .none: "none"
        case .password: "password (redacted)"
        case .key: "key (redacted)"
        }
    }

    public var debugDescription: String { description }
}

public struct SSHConnectionRequest: Sendable {
    public var host: String
    public var port: Int
    public var username: String
    public var credential: SSHCredential
    public var tmuxSession: String?

    public init(host: String, port: Int = 22, username: String, credential: SSHCredential, tmuxSession: String? = nil) {
        self.host = HostProfile.normalizedHostname(host)
        self.port = port
        self.username = username
        self.credential = credential
        self.tmuxSession = tmuxSession
    }
}

public struct SSHTimeouts: Sendable {
    public var connect: Duration
    /// Time allowed for sign-in when the server has sent no banner asking the user to act.
    public var authentication: Duration

    public init(connect: Duration = .seconds(10), authentication: Duration = .seconds(30)) {
        self.connect = connect
        self.authentication = authentication
    }
}
