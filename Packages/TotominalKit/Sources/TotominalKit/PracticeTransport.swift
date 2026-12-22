import Foundation

/// Runs the practice shell behind the same interface as a real connection.
public final class PracticeTransport: TerminalTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var shell = PracticeShell()
    private var started = false
    private let queue = TransportEventQueue()
    public let events: AsyncStream<TransportEvent>

    public init() {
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
            if !output.isEmpty { queue.push(.output(output)) }
            if let status = shell.exitStatus {
                queue.push(.exit(status))
                queue.push(.state(.disconnected(.exited(status: status))))
                queue.finish()
            }
        }
    }

    public func resize(_ size: TerminalSize) {
        locked { shell.resize(columns: size.cols) }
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
