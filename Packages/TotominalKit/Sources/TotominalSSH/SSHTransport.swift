import TotominalKit
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
#if canImport(Network)
import Network
import NIOTransportServices
#endif

/// One SSH connection with one shell channel. Network.framework on Apple platforms,
/// NIOPosix elsewhere.
public final class SSHTransport: TerminalTransport, @unchecked Sendable {
    private let request: SSHConnectionRequest
    private let knownHosts: KnownHosts
    private let decideHostKey: HostKeyDecider
    private let timeouts: SSHTimeouts
    private let queue = TransportEventQueue()
    public let events: AsyncStream<TransportEvent>

    private let lock = NSLock()
    private var channel: (any Channel)?
    private var shell: (any Channel)?
    private var closedByUser = false
    private var started = false
    private var ended = false
    /// The most specific explanation seen so far for a failure.
    private var failure: DisconnectReason?
    private var signIn: EventLoopPromise<Void>?
    private var signInDeadline: Scheduled<Void>?
    private var sawBanner = false
    private var size = TerminalSize.standard

    public init(
        request: SSHConnectionRequest, knownHosts: KnownHosts, timeouts: SSHTimeouts = SSHTimeouts(),
        decideHostKey: @escaping HostKeyDecider
    ) {
        self.request = request
        self.knownHosts = knownHosts
        self.timeouts = timeouts
        self.decideHostKey = decideHostKey
        events = queue.makeStream()
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    // MARK: Connect

    public func start(size: TerminalSize) async throws {
        let proceed = locked {
            guard !started, !closedByUser else { return false }
            started = true
            self.size = size
            return true
        }
        guard proceed else { throw DisconnectReason.closedByUser }
        queue.push(.state(.connecting))
        do {
            try await connect()
        } catch {
            let reason = locked { closedByUser ? .closedByUser : failure }
                ?? ErrorMapping.reason(for: error, host: request.host, port: request.port)
            end(reason)
            throw reason
        }
    }

    private func connect() async throws {
        let loop = Self.eventLoopGroup.next()
        let signIn = loop.makePromise(of: Void.self)
        locked { self.signIn = signIn }

        let channel: any Channel
        do {
            channel = try await makeChannel(on: loop)
        } catch {
            completeSignIn(.failure(error))
            throw error
        }
        let abandoned = locked {
            self.channel = channel
            return closedByUser
        }
        if abandoned {
            channel.close(promise: nil)
            throw DisconnectReason.closedByUser
        }
        if !channel.isActive { completeSignIn(.failure(DisconnectReason.connectionLost)) }
        armSignInDeadline()
        try await signIn.futureResult.get()
        try await openShell(on: channel)
    }

    private static var eventLoopGroup: any EventLoopGroup {
        #if canImport(Network)
        NIOTSEventLoopGroup.singleton
        #else
        MultiThreadedEventLoopGroup.singleton
        #endif
    }

    private func makeChannel(on loop: any EventLoop) async throws -> any Channel {
        let initializer: @Sendable (any Channel) -> EventLoopFuture<Void> = { [self] channel in
            channel.eventLoop.makeCompletedFuture {
                let configuration = SSHClientConfiguration(
                    userAuthDelegate: SingleOfferAuthDelegate(
                        username: request.username, credential: request.credential,
                        rejected: { [weak self, channel] reason in
                            self?.fail(reason)
                            channel.close(promise: nil)
                        }),
                    serverAuthDelegate: HostKeyDelegate(
                        host: request.host, port: request.port, knownHosts: knownHosts, decide: decideHostKey,
                        asking: { [weak self] asking in self?.hostKeyQuestion(open: asking) },
                        rejected: { [weak self] reason in self?.fail(reason) }))
                try channel.pipeline.syncOperations.addHandler(NIOSSHHandler(
                    role: .client(configuration), allocator: channel.allocator, inboundChildChannelInitializer: nil))
                try channel.pipeline.syncOperations.addHandler(ConnectionHandler(
                    banner: { [weak self] text in self?.received(banner: text) },
                    authenticated: { [weak self] in self?.completeSignIn(.success(())) },
                    failed: { [weak self] error in self?.connectionFailed(error) }))
                // NIOSSHHandler does not pass `channelInactive` on, so watch the future.
                channel.closeFuture.whenComplete { [weak self] _ in self?.connectionClosed() }
            }
        }
        let timeout = TimeAmount(timeouts.connect)
        #if canImport(Network)
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 15
        tcp.keepaliveInterval = 5
        tcp.keepaliveCount = 3
        tcp.connectionDropTime = 30
        return try await NIOTSConnectionBootstrap(group: loop)
            .connectTimeout(timeout)
            .channelOption(NIOTSChannelOptions.waitForActivity, value: false)
            .tcpOptions(tcp)
            .channelInitializer(initializer)
            .connect(host: request.host, port: request.port)
            .get()
        #else
        return try await ClientBootstrap(group: loop)
            .connectTimeout(timeout)
            .channelOption(ChannelOptions.socketOption(.so_keepalive), value: 1)
            .channelInitializer(initializer)
            .connect(host: request.host, port: request.port)
            .get()
        #endif
    }

    // MARK: Sign-in

    private func armSignInDeadline() {
        locked {
            signInDeadline?.cancel()
            signInDeadline = nil
            guard !sawBanner, let channel, signIn != nil else { return }
            signInDeadline = channel.eventLoop.scheduleTask(in: TimeAmount(timeouts.authentication)) { [weak self] in
                guard let self else { return }
                self.fail(.timedOut(host: self.request.host))
                self.locked { self.channel }?.close(promise: nil)
            }
        }
    }

    private func hostKeyQuestion(open: Bool) {
        if open {
            queue.push(.state(.verifyingHost))
            locked {
                signInDeadline?.cancel()
                signInDeadline = nil
            }
        } else {
            queue.push(.state(.authenticating(banner: nil)))
            armSignInDeadline()
        }
    }

    private func received(banner: String) {
        locked {
            // A banner may ask the user to approve in a browser, so wait as long as the server does.
            sawBanner = true
            signInDeadline?.cancel()
            signInDeadline = nil
        }
        queue.push(.banner(banner))
    }

    private func completeSignIn(_ result: Result<Void, any Error>) {
        let promise: EventLoopPromise<Void>? = locked {
            signInDeadline?.cancel()
            signInDeadline = nil
            defer { signIn = nil }
            return signIn
        }
        promise?.completeWith(result)
    }

    private func fail(_ reason: DisconnectReason) {
        locked {
            if failure == nil { failure = reason }
        }
        completeSignIn(.failure(reason))
    }

    private func connectionFailed(_ error: any Error) {
        fail(ErrorMapping.reason(for: error, host: request.host, port: request.port))
    }

    private func connectionClosed() {
        let reason = locked { failure } ?? .connectionLost
        completeSignIn(.failure(reason))
        // Before the shell exists, `start` reports the failure.
        let (hasShell, user) = locked { (shell != nil, closedByUser) }
        if hasShell { end(user ? .closedByUser : reason) }
    }

    // MARK: Shell

    private func openShell(on channel: any Channel) async throws {
        let loop = channel.eventLoop
        let started = loop.makePromise(of: Void.self)
        let created = loop.makePromise(of: (any Channel).self)
        let size = locked { self.size }
        let tmux = request.tmuxSession
        loop.execute { [self] in
            do {
                let ssh = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                ssh.createChannel(created, channelType: .session) { child, _ in
                    child.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).flatMapThrowing {
                        try child.pipeline.syncOperations.addHandler(ShellHandler(
                            output: { [weak self] bytes in self?.queue.push(.output(bytes)) },
                            started: started,
                            ended: { [weak self, channel] status in
                                self?.shellEnded(status: status, connectionActive: channel.isActive)
                            }))
                    }
                }
            } catch {
                created.fail(error)
            }
        }
        let child: any Channel
        do {
            child = try await created.futureResult.get()
        } catch {
            started.fail(error)
            throw error
        }
        locked { shell = child }
        queue.onFlowChange { [weak child] pause in
            guard let child else { return }
            child.setOption(ChannelOptions.autoRead, value: !pause).whenSuccess {
                if !pause { child.read() }
            }
        }
        // Queued before any output so the state arrives first.
        queue.push(.state(.connected))
        child.triggerUserOutboundEvent(
            SSHChannelRequestEvent.PseudoTerminalRequest(
                wantReply: true, term: "xterm-256color", terminalCharacterWidth: size.cols,
                terminalRowHeight: size.rows, terminalPixelWidth: size.pixelWidth,
                terminalPixelHeight: size.pixelHeight, terminalModes: SSHTerminalModes([:])),
            promise: nil)
        if let tmux {
            child.triggerUserOutboundEvent(
                SSHChannelRequestEvent.ExecRequest(command: HostProfile.tmuxCommand(session: tmux), wantReply: true),
                promise: nil)
        } else {
            child.triggerUserOutboundEvent(SSHChannelRequestEvent.ShellRequest(wantReply: true), promise: nil)
        }
        try await started.futureResult.get()
        let latest = locked { self.size }
        if latest != size { sendWindow(latest, to: child) }
    }

    private func shellEnded(status: Int?, connectionActive: Bool) {
        let (user, reason) = locked { (closedByUser, failure) }
        if user {
            end(.closedByUser)
        } else if status != nil || (connectionActive && reason == nil) {
            queue.push(.exit(status))
            end(.exited(status: status))
        } else {
            end(reason ?? .connectionLost)
        }
    }

    /// Reports the end once and releases the connection.
    private func end(_ reason: DisconnectReason) {
        let open: (any Channel)? = locked {
            guard !ended else { return nil }
            ended = true
            queue.push(.state(.disconnected(reason)))
            queue.finish()
            shell = nil
            defer { channel = nil }
            return channel
        }
        open?.close(promise: nil)
    }

    // MARK: Use

    public func write(_ bytes: [UInt8]) {
        guard let shell = locked({ shell }) else { return }
        let buffer = shell.allocator.buffer(bytes: bytes)
        shell.writeAndFlush(SSHChannelData(type: .channel, data: .byteBuffer(buffer)), promise: nil)
    }

    public func resize(_ size: TerminalSize) {
        let shell = locked {
            self.size = size
            return self.shell
        }
        if let shell { sendWindow(size, to: shell) }
    }

    private func sendWindow(_ size: TerminalSize, to shell: any Channel) {
        shell.triggerUserOutboundEvent(
            SSHChannelRequestEvent.WindowChangeRequest(
                terminalCharacterWidth: size.cols, terminalRowHeight: size.rows,
                terminalPixelWidth: size.pixelWidth, terminalPixelHeight: size.pixelHeight),
            promise: nil)
    }

    public func probe(_ probe: ReadOnlyProbe) async throws -> ProbeResult {
        guard let command = probe.command, let channel = locked({ shell == nil ? nil : self.channel }) else {
            throw ProbeError.unavailable
        }
        let loop = channel.eventLoop
        let done = loop.makePromise(of: ProbeResult.self)
        let created = loop.makePromise(of: (any Channel).self)
        loop.execute {
            do {
                let ssh = try channel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                ssh.createChannel(created, channelType: .session) { child, _ in
                    child.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).flatMapThrowing {
                        try child.pipeline.syncOperations.addHandler(ProbeHandler(done: done))
                    }
                }
            } catch {
                created.fail(error)
            }
        }
        created.futureResult.whenComplete { result in
            switch result {
            case .success(let child):
                child.triggerUserOutboundEvent(
                    SSHChannelRequestEvent.ExecRequest(command: command, wantReply: true), promise: nil)
                let deadline = child.eventLoop.scheduleTask(in: .seconds(Int64(ReadOnlyProbe.timeoutSeconds))) {
                    // Ignored by the handler if it has already finished.
                    if let handler = try? child.pipeline.syncOperations.handler(type: ProbeHandler.self) {
                        handler.fail(ProbeError.timedOut)
                    }
                    child.close(promise: nil)
                }
                child.closeFuture.whenComplete { _ in deadline.cancel() }
            case .failure(let error):
                // The handler was never added, so the promise is completed here.
                done.fail(error)
            }
        }
        return try await done.futureResult.get()
    }

    public func close() async {
        let (shell, channel): ((any Channel)?, (any Channel)?) = locked {
            closedByUser = true
            return (self.shell, self.channel)
        }
        shell?.close(promise: nil)
        completeSignIn(.failure(DisconnectReason.closedByUser))
        if let channel {
            try? await channel.close().get()
        }
        end(.closedByUser)
    }
}
