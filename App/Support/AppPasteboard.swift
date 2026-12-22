import UIKit

/// The clipboard the app uses. UI tests get a private one, so that they never read or
/// replace the clipboard of the machine running the simulator.
@MainActor
enum AppPasteboard {
    static let current: UIPasteboard = {
        #if DEBUG
        if UITestSupport.isActive { return .withUniqueName() }
        #endif
        return .general
    }()
}
