import TotominalKit
import Foundation

/// Types a pinned command once a new connection is waiting at its prompt. It never presses
/// Return, and gives up rather than type into anything else.
@MainActor
enum PinnedTyping {
    static func start(_ command: String, in session: PaneSession, model: AppModel) {
        Task {
            var revision = -1
            var quiet = 0
            // A minute, to allow for a password or a new server key.
            for _ in 0..<240 {
                try? await Task.sleep(for: .milliseconds(250))
                // The pane was closed, or the connection failed and says why itself.
                guard model.sessions[session.id] === session else { return }
                let controller = session.controller
                if case .disconnected = controller.state { return }
                quiet = controller.outputRevision == revision ? quiet + 1 : 0
                revision = controller.outputRevision
                // Output must have arrived and settled, so that a login message isn't typed into.
                guard controller.state == .connected, revision > 0, quiet >= 4, controller.canInsert,
                      !controller.isBusy, controller.currentText?.isEmpty != false else { continue }
                if controller.insert(command) { return }
            }
            model.tell("The pinned command wasn't typed, because no empty prompt appeared. "
                + "You can find it in the command assistant.")
        }
    }
}
