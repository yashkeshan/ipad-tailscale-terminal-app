import TotominalKit
import Foundation
import NIOCore
import NIOPosix
import NIOSSH
#if canImport(Network)
import Network
#endif

/// Turns networking errors into reasons a person can act on.
enum ErrorMapping {
    static func reason(for error: any Error, host: String, port: Int) -> DisconnectReason {
        if let reason = error as? DisconnectReason { return reason }
        if let error = error as? ChannelError {
            if case .connectTimeout = error { return .timedOut(host: host) }
            return .connectionLost
        }
        if let error = error as? NIOConnectionError {
            if let first = error.connectionErrors.first {
                return reason(for: first.error, host: host, port: port)
            }
            return .nameNotFound(host: host)
        }
        if error is SocketAddressError { return .nameNotFound(host: host) }
        if let error = error as? IOError {
            return reason(errno: error.errnoCode, host: host, port: port)
        }
        #if canImport(Network)
        if let error = error as? NWError {
            switch error {
            case .posix(let code): return reason(errno: code.rawValue, host: host, port: port)
            case .dns: return .nameNotFound(host: host)
            default: return .failed("The network reported an error.")
            }
        }
        #endif
        if let error = error as? NIOSSHError {
            if error.type == .keyExchangeNegotiationFailure || error.type == .invalidHostKeyForKeyExchange
                || error.type == .unsupportedVersion || error.type == .unknownPublicKey {
                return .unsupportedAlgorithms
            }
            if error.type == .tcpShutdown { return .connectionLost }
            return .failed("The server didn't follow the SSH protocol as expected.")
        }
        return .failed("An unexpected network error occurred.")
    }

    static func reason(errno: CInt, host: String, port: Int) -> DisconnectReason {
        switch errno {
        case ECONNREFUSED: .refused(host: host, port: port)
        case ETIMEDOUT: .timedOut(host: host)
        case EHOSTUNREACH, ENETUNREACH, ENETDOWN, EADDRNOTAVAIL: .unreachable(host: host)
        case ECONNRESET, EPIPE, ECONNABORTED, ENOTCONN: .connectionLost
        default: .failed("The system reported network error \(errno).")
        }
    }
}
