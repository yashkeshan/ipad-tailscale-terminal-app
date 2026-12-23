import Foundation

/// Why a session stopped.
public enum DisconnectReason: Error, Equatable, Sendable {
    case closedByUser
    case exited(status: Int?)
    case nameNotFound(host: String)
    case refused(host: String, port: Int)
    case timedOut(host: String)
    case unreachable(host: String)
    /// The server rejected the credential. `methods` are the ones it accepts.
    case authRejected(methods: [String])
    case unsupportedAlgorithms
    case keyUnavailable
    case hostKeyRejected
    /// The saved host keys can't be read, so the server can't be checked.
    case knownHostsUnavailable
    /// The saved host keys are damaged, so no server can be checked.
    case knownHostsDamaged
    case hostKeyChanged(oldFingerprint: String, newFingerprint: String)
    case connectionLost
    case failed(String)

    /// False for a shell that ended or was closed on purpose.
    public var isFailure: Bool {
        switch self {
        case .closedByUser, .exited: false
        default: true
        }
    }

    /// One sentence saying what happened.
    public var title: String {
        switch self {
        case .closedByUser: "Session closed."
        case .exited(let status):
            if let status, status != 0 { "The shell ended with status \(status)." } else { "The shell ended." }
        case .nameNotFound(let host): "Couldn't find “\(host)”."
        case .refused(let host, let port): "\(host) refused the connection on port \(port)."
        case .timedOut(let host): "\(host) didn't answer in time."
        case .unreachable(let host): "There is no network route to \(host)."
        case .authRejected: "The server rejected the sign-in."
        case .unsupportedAlgorithms: "This server offers no encryption method Totominal supports."
        case .keyUnavailable: "The SSH key for this computer is missing on this device."
        case .hostKeyRejected: "You didn't trust the server's key, so nothing was sent."
        case .knownHostsUnavailable: "The saved server keys can't be read yet, so nothing was sent."
        case .knownHostsDamaged: "The saved server keys are damaged, so nothing was sent."
        case .hostKeyChanged: "The server's key has changed. The connection was blocked."
        case .connectionLost: "The connection was lost."
        case .failed(let detail): "The connection failed: \(detail)"
        }
    }

    /// What to do next.
    public var nextStep: String {
        switch self {
        case .closedByUser, .exited: "Reconnect to start a new shell."
        case .nameNotFound: "Check the spelling. For a Tailscale name, open the Tailscale app and make sure it is connected."
        case .refused: "Make sure the SSH server is running. On a Mac, turn on Remote Login in Sharing settings."
        case .timedOut: "Check that the computer is awake and that your VPN is connected."
        case .unreachable: "Check this device's network and VPN connection."
        case .authRejected(let methods):
            if methods.isEmpty {
                "The server asks for a sign-in method Totominal doesn't support, such as keyboard-interactive. Enable password or public key sign-in on the server."
            } else {
                "The server accepts: \(methods.joined(separator: ", ")). Check the user name, key or password."
            }
        case .unsupportedAlgorithms:
            "Totominal needs an Ed25519 or ECDSA host key and AES-GCM. RSA-only servers aren't supported."
        case .keyUnavailable: "Edit the computer and pick another key."
        case .hostKeyRejected: "Reconnect and compare the fingerprint with the one on your server."
        case .knownHostsUnavailable: "Unlock this device, then reconnect."
        case .knownHostsDamaged:
            "Open Settings, then Trusted Computers, and choose Start Over. You'll be asked to check each fingerprint again."
        case .hostKeyChanged:
            "This can mean the server was reinstalled, or that someone is intercepting the connection. Replace the saved key only if you know why it changed."
        case .connectionLost: "Reconnect. Turn on “Resume with tmux” to keep your work running across drops."
        case .failed: "Try again. If it keeps failing, check the server's SSH log."
        }
    }
}

public enum SessionState: Equatable, Sendable {
    case idle
    case connecting
    case verifyingHost
    case authenticating(banner: String?)
    case connected
    case disconnected(DisconnectReason)

    public var isActive: Bool {
        switch self {
        case .connecting, .verifyingHost, .authenticating, .connected: true
        case .idle, .disconnected: false
        }
    }
}

public enum TransportEvent: Sendable, Equatable {
    case state(SessionState)
    case output([UInt8])
    case banner(String)
    case exit(Int?)
}

/// What the app asks the user before trusting a server it has not seen.
public struct HostKeyPrompt: Equatable, Sendable {
    public var host: String
    public var port: Int
    public var keyType: String
    public var fingerprint: String

    public init(host: String, port: Int, keyType: String, fingerprint: String) {
        self.host = host
        self.port = port
        self.keyType = keyType
        self.fingerprint = fingerprint
    }
}

public typealias HostKeyDecider = @Sendable (HostKeyPrompt) async -> Bool

/// The only commands Totominal runs beside your shell. Each case renders one fixed,
/// read-only command with its argument quoted. There is deliberately no free-form case.
public enum ReadOnlyProbe: Hashable, Sendable {
    case listDirectory(String)
    case commandNames
    case gitBranches(directory: String)

    public static let timeoutSeconds = 2
    /// Where tools put themselves when they are installed for one person. A shell adds these
    /// to its PATH as it starts, but a command run beside the shell doesn't get that PATH.
    static let personalFolders = [
        "\"$HOME/.local/bin\"", "\"$HOME/bin\"", "\"$HOME/.npm-global/bin\"", "\"$HOME\"/.nvm/versions/node/*/bin",
        "\"$HOME/.volta/bin\"", "\"$HOME/.bun/bin\"", "\"$HOME/.cargo/bin\"", "\"$HOME/go/bin\"", "\"$HOME/.opencode/bin\"",
        "\"$HOME/.lmstudio/bin\"", "\"$HOME/.pyenv/shims\"", "\"$HOME/.asdf/shims\"", "\"$HOME/.local/share/mise/shims\"",
        "/opt/homebrew/bin", "/home/linuxbrew/.linuxbrew/bin", "/usr/local/bin", "/snap/bin",
    ]
    public static let outputLimit = 128 * 1024

    /// Nil when the argument contains control characters.
    public var command: String? {
        switch self {
        case .listDirectory(let path):
            guard let quoted = Self.quotedPath(path) else { return nil }
            return "ls -1Ap -- \(quoted) 2>/dev/null | head -n 1000"
        case .commandNames:
            // The personal folders come first, so that a long PATH can't push them out.
            let personal = Self.personalFolders.joined(separator: " ")
            return "sh -c 'for d in \(personal); do ls -1 \"$d\" 2>/dev/null; done; "
                + "IFS=:; for d in $PATH; do ls -1 \"$d\" 2>/dev/null; done' | head -n 6000"
        case .gitBranches(let directory):
            guard let quoted = Self.quotedPath(directory) else { return nil }
            return "git -C \(quoted) for-each-ref --count=200 --format='%(refname:short)' refs/heads refs/remotes 2>/dev/null"
        }
    }

    /// Single quotes a path for a POSIX shell, keeping a leading `~` meaningful.
    static func quotedPath(_ path: String) -> String? {
        guard !path.unicodeScalars.contains(where: ShellText.isUnsafeScalar) else { return nil }
        if path.isEmpty { return "." }
        func single(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        if path == "~" { return "\"$HOME\"" }
        if path.hasPrefix("~/") { return "\"$HOME\"/" + single(String(path.dropFirst(2))) }
        if path.hasPrefix("-") { return single("./" + path) }
        return single(path)
    }
}

public struct ProbeResult: Equatable, Sendable {
    public var lines: [String]
    public var truncated: Bool

    public init(lines: [String], truncated: Bool = false) {
        self.lines = lines
        self.truncated = truncated
    }

    public init(bytes: [UInt8], truncated: Bool) {
        var lines = String(decoding: bytes, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        // A cut-off last line would be a wrong name.
        if truncated, !lines.isEmpty, bytes.last != 0x0A { lines.removeLast() }
        self.init(lines: lines, truncated: truncated)
    }
}

public enum ProbeError: Error, Sendable {
    case unavailable
    case timedOut
}

/// A live connection to a shell. SSH and the practice shell both conform.
public protocol TerminalTransport: Sendable {
    var events: AsyncStream<TransportEvent> { get }
    func start(size: TerminalSize) async throws
    func write(_ bytes: [UInt8])
    func resize(_ size: TerminalSize)
    func probe(_ probe: ReadOnlyProbe) async throws -> ProbeResult
    func close() async
}

/// A single consumer queue behind a transport's event stream. It reports when the
/// unread output grows large so the producer can stop reading from the network.
public final class TransportEventQueue: @unchecked Sendable {
    public static let highWaterBytes = 1 << 20
    public static let lowWaterBytes = 1 << 18

    private let lock = NSLock()
    private var items: [TransportEvent] = []
    private var head = 0
    private var waiter: CheckedContinuation<TransportEvent?, Never>?
    private var finished = false
    private var pendingBytes = 0
    private var paused = false
    private var flowHandler: (@Sendable (Bool) -> Void)?

    public init() {}

    /// Called with `true` to pause the producer and `false` to resume it.
    public func onFlowChange(_ handler: @escaping @Sendable (Bool) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        flowHandler = handler
    }

    public func makeStream() -> AsyncStream<TransportEvent> {
        AsyncStream(unfolding: { [self] in await next() }, onCancel: { [self] in finish() })
    }

    public func push(_ event: TransportEvent) {
        lock.lock()
        if finished {
            lock.unlock()
            return
        }
        if let waiter {
            self.waiter = nil
            lock.unlock()
            waiter.resume(returning: event)
            return
        }
        items.append(event)
        var handler: (@Sendable (Bool) -> Void)?
        if case .output(let bytes) = event {
            pendingBytes += bytes.count
            if !paused, pendingBytes > Self.highWaterBytes {
                paused = true
                handler = flowHandler
            }
        }
        lock.unlock()
        handler?(true)
    }

    /// Delivers what is queued, then ends the stream.
    public func finish() {
        lock.lock()
        finished = true
        let waiting = waiter
        waiter = nil
        lock.unlock()
        waiting?.resume(returning: nil)
    }

    private func next() async -> TransportEvent? {
        await withCheckedContinuation { continuation in
            lock.lock()
            if head < items.count {
                let event = items[head]
                head += 1
                if head > 64, head * 2 > items.count {
                    items.removeFirst(head)
                    head = 0
                }
                var handler: (@Sendable (Bool) -> Void)?
                if case .output(let bytes) = event {
                    pendingBytes -= bytes.count
                    if paused, pendingBytes < Self.lowWaterBytes {
                        paused = false
                        handler = flowHandler
                    }
                }
                lock.unlock()
                handler?(false)
                continuation.resume(returning: event)
            } else if finished {
                lock.unlock()
                continuation.resume(returning: nil)
            } else {
                waiter = continuation
                lock.unlock()
            }
        }
    }
}
