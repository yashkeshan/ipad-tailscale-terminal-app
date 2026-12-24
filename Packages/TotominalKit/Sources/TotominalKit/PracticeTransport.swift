import Foundation

/// Runs the practice shell behind the same interface as a real connection.
public final class PracticeTransport: TerminalTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var shell = PracticeShell()
    private var started = false
    private let queue = TransportEventQueue()
    private let replyPause: TimeInterval
    private let replies = DispatchQueue(label: "practice-replies")
    public let events: AsyncStream<TransportEvent>

    /// A real computer shows what was typed first and a command's output a moment later. The
    /// UI tests ask for such a pause, because everything at once hides mistakes in drawing.
    public init(replyPause: TimeInterval = 0) {
        self.replyPause = replyPause
        events = queue.makeStream()
    }

    public func start(size: TerminalSize) async throws {
        locked {
            guard !started else { return }
            started = true
            queue.push(.state(.connected))
            queue.push(.output(shell.start(columns: size.cols)))
        }
    }

    public func write(_ bytes: [UInt8]) {
        locked {
            guard started, shell.exitStatus == nil else { return }
            let output = shell.input(bytes)
            let status = shell.exitStatus
            guard replyPause > 0 else { return reply(output, status: status) }
            let echo = output.firstIndex(of: 0x0A).map { output[...$0] } ?? output[...]
            replies.async { [self] in
                reply(Array(echo), status: nil)
                if echo.count < output.count { Thread.sleep(forTimeInterval: replyPause) }
                reply(Array(output[echo.endIndex...]), status: status)
            }
        }
    }

    private func reply(_ output: [UInt8], status: Int?) {
        if !output.isEmpty { queue.push(.output(output)) }
        if let status {
            queue.push(.exit(status))
            queue.push(.state(.disconnected(.exited(status: status))))
            queue.finish()
        }
    }

    public func resize(_ size: TerminalSize) {
        locked {
            guard started else { return }
            let output = shell.resize(columns: size.cols)
            guard replyPause > 0 else { return reply(output, status: nil) }
            replies.async { [self] in reply(output, status: nil) }
        }
    }

    public func probe(_ probe: ReadOnlyProbe) async throws -> ProbeResult {
        locked { shell.probe(probe) }
    }

    public func close() async {
        locked {
            started = false
            queue.finish()
        }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }
}
