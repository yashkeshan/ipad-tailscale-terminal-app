import Foundation

/// The grid and pixel size of a terminal.
public struct TerminalSize: Equatable, Sendable {
    public var cols: Int
    public var rows: Int
    public var pixelWidth: Int
    public var pixelHeight: Int

    public init(cols: Int, rows: Int, pixelWidth: Int = 0, pixelHeight: Int = 0) {
        self.cols = max(2, cols)
        self.rows = max(1, rows)
        self.pixelWidth = max(0, pixelWidth)
        self.pixelHeight = max(0, pixelHeight)
    }

    public static let standard = TerminalSize(cols: 80, rows: 24)
}

/// How a saved host signs in.
public enum AuthKind: Codable, Hashable, Sendable {
    /// No credential. Used by Tailscale SSH, where the network already proved who you are.
    case none
    case password
    case key(UUID)
}

/// One saved computer.
public struct HostProfile: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var hostname: String
    public var port: Int
    public var username: String
    public var auth: AuthKind
    public var savePassword: Bool
    /// Non-nil turns on "Resume with tmux" with this session name.
    public var tmuxSession: String?
    /// Theme override used for this host's tabs.
    public var themeID: String?

    public init(
        id: UUID = UUID(), name: String, hostname: String, port: Int = 22, username: String,
        auth: AuthKind = .password, savePassword: Bool = false, tmuxSession: String? = nil,
        themeID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.hostname = hostname
        self.port = port
        self.username = username
        self.auth = auth
        self.savePassword = savePassword
        self.tmuxSession = tmuxSession
        self.themeID = themeID
    }

    public var displayName: String { name.isEmpty ? hostname : name }

    public var address: String {
        let host = hostname.contains(":") ? "[\(hostname)]" : hostname
        return port == 22 ? "\(username)@\(host)" : "\(username)@\(host):\(port)"
    }

    /// Returns the first problem with the fields, or nil when the profile can be saved.
    public var validationError: String? {
        let host = Self.normalizedHostname(hostname)
        if host.isEmpty { return "Enter a host name or IP address." }
        if host.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0.value < 32 || $0 == "/" || $0 == "@" }) {
            return "The host name can't contain spaces, “/” or “@”."
        }
        if username.trimmingCharacters(in: .whitespaces).isEmpty { return "Enter a user name." }
        if username.unicodeScalars.contains(where: { $0.value < 32 }) { return "The user name contains control characters." }
        if !(1...65535).contains(port) { return "The port must be between 1 and 65535." }
        return nil
    }

    /// Trims spaces and the brackets people type around IPv6 literals.
    public static func normalizedHostname(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("["), value.hasSuffix("]"), value.count > 2 {
            value = String(value.dropFirst().dropLast())
        }
        return value
    }

    /// A tmux session name restricted to characters that need no quoting in any shell.
    public static func sanitizedTmuxName(_ raw: String) -> String {
        let allowed = raw.unicodeScalars.filter {
            ($0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0))) || $0 == "-" || $0 == "_"
        }
        let name = String(String.UnicodeScalarView(allowed)).prefix(64)
        if name.isEmpty || name.hasPrefix("-") { return "totominal" }
        return String(name)
    }

    /// The command run on the server for "Resume with tmux". The only variable part is
    /// the sanitized session name.
    public static func tmuxCommand(session: String) -> String {
        let name = sanitizedTmuxName(session)
        return "exec sh -c 'PATH=\"$PATH:/opt/homebrew/bin:/usr/local/bin\"; "
            + "command -v tmux >/dev/null 2>&1 && exec tmux new-session -A -s \(name); "
            + "echo \"tmux was not found on this computer. Starting a normal shell.\"; "
            + "exec \"${SHELL:-/bin/sh}\" -l'"
    }
}

/// Whether the cursor is drawn as a block, a bar or an underline.
public enum CursorShape: String, Codable, CaseIterable, Sendable {
    case bar, block, underline
}

/// When the row of Esc, Ctrl and arrow keys is shown.
public enum KeyRowMode: String, Codable, CaseIterable, Sendable {
    /// Only while no hardware keyboard is attached.
    case automatic, always, never
}

public struct AppSettings: Codable, Equatable, Sendable {
    public var matchSystemAppearance: Bool
    public var themeID: String
    public var lightThemeID: String
    public var darkThemeID: String
    public var fontSize: Double
    public var cursorShape: CursorShape
    public var ghostTextEnabled: Bool
    public var suggestionBarEnabled: Bool
    public var confirmMultilinePaste: Bool
    public var allowRemoteClipboard: Bool
    public var keyRow: KeyRowMode
    public var scrollbackLines: Int
    public var hasSeenOnboarding: Bool

    public static let fontSizeRange: ClosedRange<Double> = 9...32
    public static let defaultFontSize: Double = 14

    public init() {
        matchSystemAppearance = true
        themeID = "totominal-dusk"
        lightThemeID = "totominal-dawn"
        darkThemeID = "totominal-dusk"
        fontSize = Self.defaultFontSize
        cursorShape = .bar
        ghostTextEnabled = true
        suggestionBarEnabled = true
        confirmMultilinePaste = true
        allowRemoteClipboard = false
        keyRow = .automatic
        scrollbackLines = 5000
        hasSeenOnboarding = false
    }

    // Decoding tolerates settings written by older versions.
    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchSystemAppearance = try c.decodeIfPresent(Bool.self, forKey: .matchSystemAppearance) ?? matchSystemAppearance
        themeID = try c.decodeIfPresent(String.self, forKey: .themeID) ?? themeID
        lightThemeID = try c.decodeIfPresent(String.self, forKey: .lightThemeID) ?? lightThemeID
        darkThemeID = try c.decodeIfPresent(String.self, forKey: .darkThemeID) ?? darkThemeID
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? fontSize
        cursorShape = try c.decodeIfPresent(CursorShape.self, forKey: .cursorShape) ?? cursorShape
        ghostTextEnabled = try c.decodeIfPresent(Bool.self, forKey: .ghostTextEnabled) ?? ghostTextEnabled
        suggestionBarEnabled = try c.decodeIfPresent(Bool.self, forKey: .suggestionBarEnabled) ?? suggestionBarEnabled
        confirmMultilinePaste = try c.decodeIfPresent(Bool.self, forKey: .confirmMultilinePaste) ?? confirmMultilinePaste
        allowRemoteClipboard = try c.decodeIfPresent(Bool.self, forKey: .allowRemoteClipboard) ?? allowRemoteClipboard
        keyRow = try c.decodeIfPresent(KeyRowMode.self, forKey: .keyRow) ?? keyRow
        scrollbackLines = try c.decodeIfPresent(Int.self, forKey: .scrollbackLines) ?? scrollbackLines
        hasSeenOnboarding = try c.decodeIfPresent(Bool.self, forKey: .hasSeenOnboarding) ?? hasSeenOnboarding
    }

    /// The theme to show for the current system appearance.
    public func activeThemeID(systemIsDark: Bool) -> String {
        matchSystemAppearance ? (systemIsDark ? darkThemeID : lightThemeID) : themeID
    }
}
