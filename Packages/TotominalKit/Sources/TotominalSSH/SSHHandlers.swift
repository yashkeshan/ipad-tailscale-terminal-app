import TotominalKit
import Crypto
import Foundation
import NIOCore
import NIOSSH

/// Offers the one configured credential once. A second request means it was rejected.
final class SingleOfferAuthDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    private let username: String
    private let credential: SSHCredential
    private let rejected: @Sendable (DisconnectReason) -> Void
    // Only touched on the event loop.
    private var offered = false

    init(username: String, credential: SSHCredential, rejected: @escaping @Sendable (DisconnectReason) -> Void) {
        self.username = username
        self.credential = credential
        self.rejected = rejected
    }

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        if offered {
            var names: [String] = []
            if availableMethods.contains(.publicKey) { names.append("public key") }
            if availableMethods.contains(.password) { names.append("password") }
            nextChallengePromise.succeed(nil)
            rejected(.authRejected(methods: names))
            return
        }
        offered = true
        let offer: NIOSSHUserAuthenticationOffer.Offer
        switch credential {
        case .none:
            offer = .none
        case .password(let password):
            offer = .password(.init(password: password))
        case .key(let material):
            do {
                offer = .privateKey(.init(privateKey: try Self.privateKey(material)))
            } catch {
                nextChallengePromise.succeed(nil)
                rejected(.keyUnavailable)
                return
            }
        }
        nextChallengePromise.succeed(NIOSSHUserAuthenticationOffer(username: username, serviceName: "", offer: offer))
    }

    static func privateKey(_ material: SSHKeyMaterial) throws -> NIOSSHPrivateKey {
        switch material.storage {
        case .ed25519(let data):
            return NIOSSHPrivateKey(ed25519Key: try Curve25519.Signing.PrivateKey(rawRepresentation: data))
        case .p256(let data):
            return NIOSSHPrivateKey(p256Key: try P256.Signing.PrivateKey(rawRepresentation: data))
        case .p384(let data):
            return NIOSSHPrivateKey(p384Key: try P384.Signing.PrivateKey(rawRepresentation: data))
        case .p521(let data):
            return NIOSSHPrivateKey(p521Key: try P521.Signing.PrivateKey(rawRepresentation: data))
        case .secureEnclaveP256(let blob, _):
            #if canImport(Darwin)
            return NIOSSHPrivateKey(secureEnclaveP256Key: try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation: blob))
            #else
            _ = blob
            throw DisconnectReason.keyUnavailable
            #endif
        }
    }
}

/// Checks the server's key against the saved ones, asking the user about a new server.
final class HostKeyDelegate: NIOSSHClientServerAuthenticationDelegate, @unchecked Sendable {
    private let host: String
    private let port: Int
    private let knownHosts: KnownHosts
    private let decide: HostKeyDecider
    private let asking: @Sendable (Bool) -> Void
    private let rejected: @Sendable (DisconnectReason) -> Void

    init(
        host: String, port: Int, knownHosts: KnownHosts, decide: @escaping HostKeyDecider,
        asking: @escaping @Sendable (Bool) -> Void, rejected: @escaping @Sendable (DisconnectReason) -> Void
    ) {
        self.host = host
        self.port = port
        self.knownHosts = knownHosts
        self.decide = decide
        self.asking = asking
        self.rejected = rejected
    }

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let line = String(openSSHPublicKey: hostKey)
        switch knownHosts.verdict(host: host, port: port, publicKey: line) {
        case .trusted:
            validationCompletePromise.succeed(())
        case .unavailable:
            rejected(.knownHostsUnavailable)
            validationCompletePromise.fail(DisconnectReason.knownHostsUnavailable)
        case .damaged:
            rejected(.knownHostsDamaged)
            validationCompletePromise.fail(DisconnectReason.knownHostsDamaged)
        case .changed(let old, let new):
            let reason = DisconnectReason.hostKeyChanged(oldFingerprint: old, newFingerprint: new)
            rejected(reason)
            validationCompletePromise.fail(reason)
        case .unknown(let fingerprint):
            let prompt = HostKeyPrompt(
                host: host, port: port, keyType: String(line.prefix { $0 != " " }), fingerprint: fingerprint)
            asking(true)
            Task { [knownHosts, decide, host, port, asking, rejected] in
                if await decide(prompt) {
                    knownHosts.trust(host: host, port: port, publicKey: line)
                    asking(false)
                    validationCompletePromise.succeed(())
                } else {
                    rejected(.hostKeyRejected)
                    validationCompletePromise.fail(DisconnectReason.hostKeyRejected)
                }
            }
        }
    }
}

/// Watches the connection itself: banners, the end of sign-in and errors.
final class ConnectionHandler: ChannelInboundHandler {
    typealias InboundIn = Any

    private let banner: @Sendable (String) -> Void
    private let authenticated: @Sendable () -> Void
    private let failed: @Sendable (any Error) -> Void

    init(
        banner: @escaping @Sendable (String) -> Void, authenticated: @escaping @Sendable () -> Void,
        failed: @escaping @Sendable (any Error) -> Void
    ) {
        self.banner = banner
        self.authenticated = authenticated
        self.failed = failed
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if let event = event as? NIOUserAuthBannerEvent {
            banner(event.message)
        } else if event is UserAuthSuccessEvent {
            authenticated()
        }
        context.fireUserInboundEventTriggered(event)
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        failed(error)
        context.close(promise: nil)
    }
}

/// The interactive shell channel.
final class ShellHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let output: @Sendable ([UInt8]) -> Void
    private let started: EventLoopPromise<Void>
    private let ended: @Sendable (_ status: Int?) -> Void
    private var replies = 0
    private var status: Int?
    private var completedStart = false

    init(
        output: @escaping @Sendable ([UInt8]) -> Void, started: EventLoopPromise<Void>,
        ended: @escaping @Sendable (Int?) -> Void
    ) {
        self.output = output
        self.started = started
        self.ended = ended
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        if case .byteBuffer(let buffer) = message.data {
            output(Array(buffer.readableBytesView))
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case is ChannelSuccessEvent:
            replies += 1
            // One for the terminal, one for the shell.
            if replies == 2 { completeStart(nil) }
        case is ChannelFailureEvent:
            completeStart(DisconnectReason.failed("The server refused to start a shell."))
            context.close(promise: nil)
        case let exit as SSHChannelRequestEvent.ExitStatus:
            status = exit.exitStatus
        case is SSHChannelRequestEvent.ExitSignal:
            status = status ?? -1
        case ChannelEvent.inputClosed:
            context.close(promise: nil)
        default:
            break
        }
        context.fireUserInboundEventTriggered(event)
    }

    private func completeStart(_ error: (any Error)?) {
        guard !completedStart else { return }
        completedStart = true
        if let error { started.fail(error) } else { started.succeed(()) }
    }

    func channelInactive(context: ChannelHandlerContext) {
        completeStart(DisconnectReason.connectionLost)
        ended(status)
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        completeStart(error)
        context.close(promise: nil)
    }
}

/// Collects the output of one read-only probe.
final class ProbeHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private var bytes: [UInt8] = []
    private var truncated = false
    private let done: EventLoopPromise<ProbeResult>
    private var completed = false

    init(done: EventLoopPromise<ProbeResult>) {
        self.done = done
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let message = unwrapInboundIn(data)
        guard message.type == .channel, case .byteBuffer(let buffer) = message.data, !truncated else { return }
        let room = ReadOnlyProbe.outputLimit - bytes.count
        if buffer.readableBytes > room {
            truncated = true
            bytes += buffer.readableBytesView.prefix(room)
            finish()
            context.close(promise: nil)
        } else {
            bytes += buffer.readableBytesView
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        if event is ChannelFailureEvent {
            fail(ProbeError.unavailable)
            context.close(promise: nil)
        } else if let event = event as? ChannelEvent, event == .inputClosed {
            context.close(promise: nil)
        }
        context.fireUserInboundEventTriggered(event)
    }

    func channelInactive(context: ChannelHandlerContext) {
        finish()
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        fail(error)
        context.close(promise: nil)
    }

    private func finish() {
        guard !completed else { return }
        completed = true
        done.succeed(ProbeResult(bytes: bytes, truncated: truncated))
    }

    func fail(_ error: any Error) {
        guard !completed else { return }
        completed = true
        done.fail(error)
    }
}
