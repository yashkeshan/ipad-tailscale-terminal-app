import Foundation

/// One instruction for turning on SSH, with the command to copy where there is one.
public struct SetupStep: Hashable, Sendable {
    public var text: String
    public var command: String?

    public init(_ text: String, command: String? = nil) {
        self.text = text
        self.command = command
    }
}

public enum SetupSignIn: String, CaseIterable, Sendable {
    case password, key, tailscale
}

/// How this device reaches the computer. It changes the example and what an entry is checked for.
public enum SetupRoute: String, CaseIterable, Sendable {
    case localNetwork, vpn, publicAddress

    public var title: String {
        switch self {
        case .localNetwork: "Same network"
        case .vpn: "VPN"
        case .publicAddress: "Public address"
        }
    }

    public var detail: String {
        switch self {
        case .localNetwork: "Both are on the same Wi-Fi. Use the computer's name followed by .local, or its local address."
        case .vpn: "Connect your VPN first. With Tailscale, use the machine name or its 100.x address."
        case .publicAddress: "Use the domain name or public IP address."
        }
    }

    public var example: String {
        switch self {
        case .localNetwork: "studio.local"
        case .vpn: "studio or 100.64.0.10"
        case .publicAddress: "server.example.com"
        }
    }

    /// Advice about an address that doesn't look like this route. It never blocks, since
    /// networks are set up in more ways than can be listed here.
    public func advice(for raw: String) -> String? {
        let address = HostProfile.normalizedHostname(raw).lowercased()
        guard !address.isEmpty else { return nil }
        let kind = AddressKind(address)
        switch self {
        case .localNetwork:
            if kind == .vpn { return "That looks like a VPN address. Check that the VPN is connected." }
            if kind == .bareName { return "If this name doesn't connect, try \(address).local." }
        case .vpn:
            if kind == .local || kind == .privateAddress {
                return "That address works only on the same network, unless your VPN shares that network."
            }
        case .publicAddress:
            if kind == .local || kind == .privateAddress || kind == .vpn || kind == .bareName {
                return "That doesn't look like a public address, so it may not work away from home."
            }
        }
        return nil
    }
}

private enum AddressKind {
    case local, privateAddress, vpn, bareName, other

    init(_ address: String) {
        let parts = address.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        if parts.count == 4, parts.allSatisfy({ $0.map { (0...255).contains($0) } == true }) {
            let a = parts[0] ?? 0, b = parts[1] ?? 0
            if a == 100 && (64...127).contains(b) {
                self = .vpn
            } else if a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) || (a == 169 && b == 254) {
                self = .privateAddress
            } else {
                self = .other
            }
        } else if address.contains(":") {
            if address.hasPrefix("fd7a:") {
                self = .vpn
            } else if ["fe80:", "fc", "fd"].contains(where: address.hasPrefix) {
                self = .privateAddress
            } else {
                self = .other
            }
        } else if address.hasSuffix(".local") {
            self = .local
        } else if address.hasSuffix(".ts.net") {
            self = .vpn
        } else {
            self = address.contains(".") ? .other : .bareName
        }
    }
}

/// The usual settings for a kind of computer. A template only fills in the form: it never
/// adds a computer by itself.
public struct SetupTemplate: Identifiable, Hashable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case mac, workstation, homeServer, cloud
    }

    public var kind: Kind
    public var title: String
    public var summary: String
    /// An SF Symbol.
    public var symbol: String
    /// Filled in only where most computers of this kind share it.
    public var suggestedUsername: String
    public var usernameHint: String
    public var suggestedPort: Int
    public var suggestedRoute: SetupRoute
    public var suggestedSignIn: SetupSignIn
    public var suggestedTmuxSession: String?
    public var suggestedThemeID: String?
    public var steps: [SetupStep]

    public var id: Kind { kind }

    public func routeExample(_ route: SetupRoute) -> String {
        switch (kind, route) {
        case (.homeServer, .localNetwork): "raspberrypi.local"
        case (.workstation, .localNetwork): "workstation.local"
        default: route.example
        }
    }

    /// Tailscale's own SSH server runs on Linux. The Mac app from the store has none.
    public func signInChoices(route: SetupRoute) -> [SetupSignIn] {
        route == .vpn && kind != .mac ? [.password, .key, .tailscale] : [.password, .key]
    }

    public static func of(_ kind: Kind) -> SetupTemplate {
        // Every case is in the list; a test checks it.
        all.first { $0.kind == kind }!
    }

    private static let linuxSteps = [
        SetupStep("On Debian or Ubuntu, install the SSH server:", command: "sudo apt install openssh-server"),
        SetupStep("Then turn it on:", command: "sudo systemctl enable --now ssh"),
    ]

    public static let all: [SetupTemplate] = [
        SetupTemplate(
            kind: .mac, title: "Mac", summary: "A Mac at home or work", symbol: "laptopcomputer",
            suggestedUsername: "", usernameHint: "Your account name on the Mac. Run whoami in Terminal to see it.",
            suggestedPort: 22, suggestedRoute: .localNetwork, suggestedSignIn: .password,
            suggestedTmuxSession: nil, suggestedThemeID: nil,
            steps: [
                SetupStep("On the Mac, open System Settings > General > Sharing."),
                SetupStep("Turn on Remote Login."),
                SetupStep("Click the info button beside it to see who may sign in. Your account should be listed."),
            ]),
        SetupTemplate(
            kind: .workstation, title: "AI workstation", summary: "A Linux computer, with or without a GPU",
            symbol: "cpu", suggestedUsername: "", usernameHint: "The name you sign in with on that computer.",
            suggestedPort: 22, suggestedRoute: .vpn, suggestedSignIn: .key,
            suggestedTmuxSession: nil, suggestedThemeID: nil, steps: linuxSteps),
        SetupTemplate(
            kind: .homeServer, title: "Home server", summary: "Raspberry Pi, NAS or mini PC", symbol: "house",
            suggestedUsername: "", usernameHint: "The user name you chose when setting it up.",
            suggestedPort: 22, suggestedRoute: .localNetwork, suggestedSignIn: .password,
            suggestedTmuxSession: nil, suggestedThemeID: nil,
            steps: [
                SetupStep("On a Raspberry Pi, open its settings and choose Interface Options > SSH:", command: "sudo raspi-config"),
            ] + linuxSteps),
        SetupTemplate(
            kind: .cloud, title: "Cloud server", summary: "A rented Linux server", symbol: "cloud",
            suggestedUsername: "", usernameHint: "Your provider shows it. Often ubuntu, admin or root.",
            suggestedPort: 22, suggestedRoute: .publicAddress, suggestedSignIn: .key,
            suggestedTmuxSession: nil, suggestedThemeID: nil,
            steps: [
                SetupStep("Most cloud servers already run SSH. Copy the address and user name your provider shows."),
                SetupStep("If it can't be reached, allow TCP port 22 in the provider's firewall."),
            ]),
    ]
}

/// What guided setup has collected so far.
public struct SetupDraft: Sendable {
    /// Kept, so that pressing Connect twice doesn't add the computer twice.
    public let id: UUID
    public var template: SetupTemplate
    public var route: SetupRoute
    public var address = ""
    public var username: String
    public var name = ""
    public var port: String
    public var signIn: SetupSignIn
    public var usesTmux: Bool
    public var themeID: String?
    public var savePassword = true
    public var keyID: UUID?

    public init(template: SetupTemplate, id: UUID = UUID()) {
        self.id = id
        self.template = template
        route = template.suggestedRoute
        username = template.suggestedUsername
        port = HostProfile.portText(template.suggestedPort)
        signIn = template.suggestedSignIn
        usesTmux = template.suggestedTmuxSession != nil
        themeID = template.suggestedThemeID
    }

    /// The first part of a host name, so that nobody has to invent one. An IP address is kept.
    public var suggestedName: String {
        let address = HostProfile.normalizedHostname(address)
        if address.contains(":") || address.split(separator: ".").allSatisfy({ Int($0) != nil }) { return address }
        return address.split(separator: ".").first.map(String.init) ?? address
    }

    public var profile: HostProfile {
        let choices = template.signInChoices(route: route)
        let chosen = choices.contains(signIn) ? signIn : template.suggestedSignIn
        let auth: AuthKind = switch chosen {
        case .password: .password
        case .tailscale: .none
        case .key: keyID.map(AuthKind.key) ?? .password
        }
        let typed = name.trimmingCharacters(in: .whitespaces)
        return HostProfile(
            id: id, name: typed.isEmpty ? suggestedName : typed,
            hostname: HostProfile.normalizedHostname(address), port: HostProfile.port(from: port),
            username: username.trimmingCharacters(in: .whitespaces), auth: auth,
            savePassword: chosen == .password && savePassword,
            tmuxSession: usesTmux ? (template.suggestedTmuxSession ?? "main") : nil, themeID: themeID)
    }

    /// What stops the address step from being finished.
    public var addressProblem: String? {
        var value = profile
        value.auth = .password
        return value.validationError
    }

    /// What stops Connect.
    public var problem: String? {
        if let addressProblem { return addressProblem }
        if signIn == .key && keyID == nil { return "Choose or create a key." }
        return nil
    }
}
