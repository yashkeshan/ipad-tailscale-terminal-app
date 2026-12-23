import TotominalKit
import SwiftUI

/// What a header or tab says about a session. A session that is fine says nothing.
enum PaneStatus: Equatable {
    case quiet, connecting, running, failed

    @MainActor init(_ session: PaneSession, isFocused: Bool) {
        switch session.controller.state {
        case .connecting, .verifyingHost, .authenticating:
            self = .connecting
        case .connected:
            // The focused pane shows for itself that something is running.
            self = !isFocused && session.controller.isBusy ? .running : .quiet
        case .disconnected(let reason):
            self = Self.isFailure(reason) ? .failed : .quiet
        case .idle:
            self = .quiet
        }
    }

    /// A shell that ended or was closed on purpose is not a failure.
    static func isFailure(_ reason: DisconnectReason) -> Bool {
        switch reason {
        case .closedByUser, .exited: false
        default: true
        }
    }

    var words: String? {
        switch self {
        case .quiet: nil
        case .connecting: "Connecting"
        case .running: "Running"
        case .failed: "Failed"
        }
    }
}
