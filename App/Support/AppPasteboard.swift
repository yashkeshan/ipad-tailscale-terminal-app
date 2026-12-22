import UIKit

/// The clipboard the app uses. Under UI tests it is a value in memory, so that they never
/// read or replace the clipboard of the machine running the simulator, and don't depend on
/// the app being in front when the test sets it.
@MainActor
enum AppPasteboard {
    static var string: String? {
        get {
            #if DEBUG
            if UITestSupport.isActive { return TestLog.shared.clipboard }
            #endif
            return UIPasteboard.general.string
        }
        set {
            #if DEBUG
            if UITestSupport.isActive {
                TestLog.shared.clipboard = newValue
                return
            }
            #endif
            UIPasteboard.general.string = newValue
        }
    }
}
