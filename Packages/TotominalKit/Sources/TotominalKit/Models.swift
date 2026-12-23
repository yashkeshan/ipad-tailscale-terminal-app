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
    /// Which badge colour it has. Given when it is saved; see `withBadges`.
    public var badge: Int?

    public init(
        id: UUID = UUID(), name: String, hostname: String, port: Int = 22, username: String,
        auth: AuthKind = .password, savePassword: Bool = false, tmuxSession: String? = nil,
        themeID: String? = nil, badge: Int? = nil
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
        self.badge = badge
    }

    /// Gives every computer without a badge colour the one that the fewest others have, so
    /// that the first few never look alike. Colours already given stay.
    public static func withBadges(_ hosts: [HostProfile]) -> [HostProfile] {
        var used = [Int](repeating: 0, count: AppTheme.badgeCount)
        for host in hosts {
            if let badge = host.badge, used.indices.contains(badge) { used[badge] += 1 }
        }
        return hosts.map { host in
            if let badge = host.badge, used.indices.contains(badge) { return host }
            var host = host
            let next = used.indices.min { used[$0] < used[$1] } ?? 0
            used[next] += 1
            host.badge = next
            return host
        }
    }

    /// Only what identifies the computer is required, so that files written by older or
    /// newer versions keep loading. An unknown way to sign in asks for a password.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            name: c.value(.name, or: ""),
            hostname: try c.decode(String.self, forKey: .hostname),
            port: c.value(.port, or: 22),
            username: try c.decode(String.self, forKey: .username),
            auth: c.value(.auth, or: .password),
            savePassword: c.value(.savePassword, or: false),
            tmuxSession: c.value(.tmuxSession, or: String?.none),
            themeID: c.value(.themeID, or: String?.none),
            badge: c.value(.badge, or: Int?.none))
    }

    /// Whether connecting needs nothing from the user. The server's key is still checked.
    public func canSignInWithoutAsking(hasSavedPassword: Bool, hasKey: (UUID) -> Bool) -> Bool {
        switch auth {
        case .none: true
        case .password: hasSavedPassword
        case .key(let id): hasKey(id)
        }
    }

    /// Port fields start empty with 22 behind them, so that another one is typed, not edited.
    public static let standardPort = 22

    public static func portText(_ port: Int) -> String {
        port == standardPort ? "" : String(port)
    }

    /// Nothing typed means the standard port. Anything that isn't a number fails validation.
    public static func port(from text: String) -> Int {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? standardPort : Int(text) ?? 0
    }

    public var displayName: String { name.isEmpty ? hostname : name }

    public var address: String {
        let host = hostname.contains(":") ? "[\(hostname)]" : hostname
        return port == 22 ? "\(username)@\(host)" : "\(username)@\(host):\(port)"
    }

    /// Returns the first problem with the fields, or nil when the profile can be saved.
    public var validationError: String? {
        let host = Self.normalizedHostname(hostname)
        if host.isEmpty { return "Enter an address, such as studio.local." }
        if host.unicodeScalars.contains(where: { $0.properties.isWhitespace || $0.value < 32 || $0 == "/" || $0 == "@" }) {
            return "The address can't contain spaces, “/” or “@”."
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

/// When the colours turn warmer.
public enum ComfortMode: String, Codable, CaseIterable, Sendable {
    case evening, always, off
}

/// When closing a pane or tab asks first.
public enum CloseConfirmation: String, Codable, CaseIterable, Sendable {
    case whenBusy, always, never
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
    /// Connect restored panes on launch, where that needs no questions.
    public var reconnectOnLaunch: Bool
    public var closeConfirmation: CloseConfirmation
    /// Offer a likely next command on an empty line.
    public var predictsNextCommand: Bool
    /// Let Siri, Spotlight and Shortcuts know the names of the hosts.
    public var sharesWithSiri: Bool
    public var comfort: ComfortMode
    /// How warm the colours get, from 0 to 1.
    public var warmth: Double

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
        reconnectOnLaunch = false
        closeConfirmation = .whenBusy
        predictsNextCommand = true
        sharesWithSiri = true
        comfort = .evening
        warmth = 0.6
    }

    // Each field stands alone: a missing or unknown value takes that field's default.
    public init(from decoder: any Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        matchSystemAppearance = c.value(.matchSystemAppearance, or: matchSystemAppearance)
        themeID = c.value(.themeID, or: themeID)
        lightThemeID = c.value(.lightThemeID, or: lightThemeID)
        darkThemeID = c.value(.darkThemeID, or: darkThemeID)
        fontSize = c.value(.fontSize, or: fontSize)
        cursorShape = c.value(.cursorShape, or: cursorShape)
        ghostTextEnabled = c.value(.ghostTextEnabled, or: ghostTextEnabled)
        suggestionBarEnabled = c.value(.suggestionBarEnabled, or: suggestionBarEnabled)
        confirmMultilinePaste = c.value(.confirmMultilinePaste, or: confirmMultilinePaste)
        allowRemoteClipboard = c.value(.allowRemoteClipboard, or: allowRemoteClipboard)
        keyRow = c.value(.keyRow, or: keyRow)
        scrollbackLines = c.value(.scrollbackLines, or: scrollbackLines)
        hasSeenOnboarding = c.value(.hasSeenOnboarding, or: hasSeenOnboarding)
        reconnectOnLaunch = c.value(.reconnectOnLaunch, or: reconnectOnLaunch)
        closeConfirmation = c.value(.closeConfirmation, or: closeConfirmation)
        predictsNextCommand = c.value(.predictsNextCommand, or: predictsNextCommand)
        sharesWithSiri = c.value(.sharesWithSiri, or: sharesWithSiri)
        comfort = c.value(.comfort, or: comfort)
        warmth = min(1, max(0, c.value(.warmth, or: warmth)))
        fontSize = min(Self.fontSizeRange.upperBound, max(Self.fontSizeRange.lowerBound, fontSize))
        scrollbackLines = min(100_000, max(0, scrollbackLines))
    }

    /// The theme to show for the current system appearance.
    public func activeThemeID(systemIsDark: Bool) -> String {
        matchSystemAppearance ? (systemIsDark ? darkThemeID : lightThemeID) : themeID
    }
}

/// The password typed in one pane, and whether it should be remembered.
public struct PasswordMemory: Sendable {
    /// Kept in memory for reconnecting.
    public private(set) var typed: String?
    private var savingRequested = false

    public init() {}

    public mutating func entered(_ password: String, save: Bool) {
        typed = password
        savingRequested = save
    }

    /// A rejected saved password is never tried again without asking.
    public func needsPrompt(hasSaved: Bool, savedWasRejected: Bool) -> Bool {
        typed == nil && (!hasSaved || savedWasRejected)
    }

    /// The password to store now that the server has accepted it, if the user asked.
    public mutating func signedIn() -> String? {
        defer { savingRequested = false }
        return savingRequested ? typed : nil
    }

    public mutating func rejected() {
        typed = nil
        savingRequested = false
    }
}
