// The integration tests start `sshd`, so they run on Linux only.
#if os(Linux)
import TotominalKit
import TotominalSSH
import Foundation
import Glibc
import SwiftTerm
import Testing

/// Settings written by scripts/test-servers.sh.
struct Servers {
    static let environment = ProcessInfo.processInfo.environment
    static let required = environment["TOTOMINAL_REQUIRE_SERVERS"] == "1"
    static let sshdPort = environment["TOTOMINAL_SSHD_PORT"].flatMap(Int.init)
    static let nonePort = environment["TOTOMINAL_NONE_PORT"].flatMap(Int.init)
    static let passwordPort = environment["TOTOMINAL_PASSWORD_PORT"].flatMap(Int.init)
    static let password = environment["TOTOMINAL_PASSWORD"] ?? ""
    static let directory = environment["TOTOMINAL_SSHD_DIR"] ?? ""
    static let user = environment["TOTOMINAL_SSHD_USER"] ?? ""
    static let sshdBinary = environment["TOTOMINAL_SSHD_BIN"] ?? "/usr/sbin/sshd"

    static func key(_ name: String = "client_ed25519") throws -> SSHKeyMaterial {
        let text = try String(contentsOfFile: "\(directory)/\(name)", encoding: .utf8)
        return try OpenSSHKeyParser.parse(text).key
    }

    static func request(
        credential: SSHCredential? = nil, port: Int? = nil, username: String? = nil
    ) throws -> SSHConnectionRequest {
        let offered = try credential ?? .key(key())
        return SSHConnectionRequest(
            host: "127.0.0.1", port: port ?? sshdPort ?? 0, username: username ?? user, credential: offered)
    }
}

/// Reads one transport's events and keeps what arrived.
final class Client: @unchecked Sendable {
    let transport: SSHTransport
    private let lock = NSLock()
    private var bytes: [UInt8] = []
    private var seenStates: [SessionState] = []
    private var seenBanners: [String] = []
    private var seenExit: Int??
    private var reader: Task<Void, Never>?

    init(_ request: SSHConnectionRequest, knownHosts: KnownHosts = KnownHosts(), trust: Bool = true,
         timeouts: SSHTimeouts = SSHTimeouts()) {
        transport = SSHTransport(request: request, knownHosts: knownHosts, timeouts: timeouts) { _ in trust }
        let events = transport.events
        reader = Task { [weak self] in
            for await event in events { self?.record(event) }
        }
    }

    private func record(_ event: TransportEvent) {
        lock.withLock {
            switch event {
            case .output(let new): bytes += new
            case .state(let state): seenStates.append(state)
            case .banner(let text): seenBanners.append(text)
            case .exit(let status): seenExit = status
            }
        }
    }

    var output: [UInt8] { lock.withLock { bytes } }
    var text: String { String(decoding: output, as: UTF8.self) }
    var states: [SessionState] { lock.withLock { seenStates } }
    var banners: [String] { lock.withLock { seenBanners } }
    var exitStatus: Int?? { lock.withLock { seenExit } }

    var endReason: DisconnectReason? {
        for state in states {
            if case .disconnected(let reason) = state { return reason }
        }
        return nil
    }

    func start(_ size: TerminalSize = .standard) async throws {
        try await transport.start(size: size)
    }

    func run(_ command: String) {
        transport.write(Array((command + "\r").utf8))
    }

    func waitFor(_ text: String, timeout: Duration = .seconds(15), sourceLocation: SourceLocation = #_sourceLocation) async {
        await until("output containing \(text.debugDescription)", timeout: timeout, sourceLocation: sourceLocation) {
            self.text.contains(text)
        }
    }
}

func until(
    _ what: String, timeout: Duration = .seconds(15), sourceLocation: SourceLocation = #_sourceLocation,
    isolation: isolated (any Actor)? = #isolation, _ condition: () -> Bool
) async {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now > deadline {
            Issue.record("timed out waiting for \(what)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(10))
    }
}

/// Starts a program without a shell. Foundation's `Process` can hang on Linux while
/// another child process is still running, so this uses `posix_spawn` directly.
func spawn(_ path: String, _ arguments: [String], output: CInt? = nil) throws -> pid_t {
    var actions = posix_spawn_file_actions_t()
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    if let output {
        posix_spawn_file_actions_adddup2(&actions, output, 1)
    } else {
        posix_spawn_file_actions_addopen(&actions, 1, "/dev/null", O_WRONLY, 0)
    }
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0)
    var argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
    defer { for pointer in argv { free(pointer) } }
    var pid = pid_t()
    let status = posix_spawn(&pid, path, &actions, nil, &argv, environ)
    guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EPERM) }
    return pid
}

/// Runs a program to completion, off the cooperative thread pool, and returns its output.
@discardableResult
func tool(_ path: String, _ arguments: [String]) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
        DispatchQueue.global().async {
            continuation.resume(with: Result { try runProgram(path, arguments) })
        }
    }
}

private func runProgram(_ path: String, _ arguments: [String]) throws -> String {
    var ends: [CInt] = [0, 0]
    guard pipe(&ends) == 0 else { throw POSIXError(.EMFILE) }
    // Children spawned by other tests must not keep this pipe open.
    _ = fcntl(ends[0], F_SETFD, FD_CLOEXEC)
    _ = fcntl(ends[1], F_SETFD, FD_CLOEXEC)
    let pid: pid_t
    do {
        pid = try spawn(path, arguments, output: ends[1])
    } catch {
        close(ends[0])
        close(ends[1])
        throw error
    }
    close(ends[1])
    let data = FileHandle(fileDescriptor: ends[0], closeOnDealloc: true).readDataToEndOfFile()
    var status: CInt = 0
    waitpid(pid, &status, 0)
    return String(decoding: data, as: UTF8.self)
}

func makeTemporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("totominal-\(UUID().uuidString.prefix(8))")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.resolvingSymlinksInPath()
}

/// A real emulator for driving a `SessionController` over SSH.
@MainActor
final class HeadlessSurface: TerminalSurface {
    let terminal: HeadlessTerminal
    private(set) var size: TerminalSize
    weak var controller: SessionController?
    private var observation: TerminalOscObservation?

    init(cols: Int = 120, rows: Int = 30) {
        size = TerminalSize(cols: cols, rows: rows)
        terminal = HeadlessTerminal(options: TerminalOptions(cols: cols, rows: rows, scrollback: 2000)) { _ in }
        observation = terminal.terminal.observeOscEvents(codes: [0, 2, 7, 133]) { [weak self] event in
            Task { @MainActor in
                guard let self else { return }
                let top = self.terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)).liveTopRow
                self.controller?.handleOSC(
                    code: event.code, payload: event.payload, row: top + event.cursor.row, column: event.cursor.col)
            }
        }
    }

    func feed(_ bytes: [UInt8]) {
        terminal.dataReceived(slice: bytes[...])
    }

    func screenState(rows: Range<Int>?) -> ScreenState? {
        ScreenState(terminal.terminalContentSnapshot(region: rows.map { .rows($0) } ?? .history(maximumScrollbackRows: 0)))
    }

    var text: String {
        terminal.terminalContentSnapshot(region: .all).rows.map { row in
            var line = row.text
            while line.last == " " { line.removeLast() }
            return line
        }.joined(separator: "\n")
    }
}
#endif
