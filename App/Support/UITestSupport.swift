#if DEBUG
import TotominalKit
import Observation
import UIKit

/// What the app saw, for a UI test that fails: the last key presses (codes and modifiers,
/// which under test are the test's own) and commands. It also stands in for the clipboard.
@MainActor
@Observable
final class TestLog {
    private let _$observationRegistrar = LateNotice()
    static let shared = TestLog()
    private(set) var events: [String] = []
    private(set) var primes = 0
    private(set) var heldListShown = 0
    private(set) var heldListHidden = 0
    var clipboard: String?
    /// The text each terminal shows, by session.
    private(set) var screens: [UUID: String] = [:]
    @ObservationIgnored private var sequence = 0

    /// What the "keys" probe shows. The long name lets CI find these hooks in a binary.
    var summary: String {
        "totominal-ui-test-keys-probe prime=\(primes) shown=\(heldListShown) hidden=\(heldListHidden)\n"
            + events.joined(separator: "\n")
    }

    func add(_ event: String) {
        guard UITestSupport.isActive else { return }
        sequence += 1
        events.append("\(sequence) \(event)")
        if events.count > 20 { events.removeFirst() }
    }

    func show(_ text: String, in session: UUID) {
        if screens[session] != text { screens[session] = text }
    }

    func presses(_ presses: Set<UIPress>, _ phase: String) {
        for key in presses.compactMap({ $0.key }) {
            add("\(phase) key=\(key.keyCode.rawValue) modifiers=\(key.modifierFlags.rawValue)")
        }
    }

    /// The tests' own ⌃⌥⌘P arrived, so the hardware keyboard reaches the app.
    func prime() {
        primes += 1
        add("prime")
    }

    func heldList(shown: Bool) {
        if shown { heldListShown += 1 } else { heldListHidden += 1 }
        add(shown ? "held list shown" : "held list hidden")
    }
}

/// Fixed, harmless answers. The second is dressed up, to show that answers are cleaned.
struct FakeCommandModel: CommandModel {
    enum Mode { case answers, unavailable, fails }
    struct Failure: Error {}

    let mode: Mode

    var availability: AssistantAvailability {
        mode == .unavailable ? .unavailable("Apple Intelligence is turned off.") : .available
    }

    func answers(to question: String, folder: String?, system: String?, tools: [String]) async throws
        -> [(command: String, explanation: String)]
    {
        if mode == .fails { throw Failure() }
        return [("echo from-the-assistant", "Prints a line of text"), ("`$ pwd`", "Shows the current folder")]
    }
}

/// Hooks for the UI tests. Compiled only into debug builds.
@MainActor
enum UITestSupport {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing")
    }

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

    /// Short enough for a key press that XCUITest synthesizes, which lasts half a second.
    static var heldListDelay: Duration? {
        isActive && arguments.contains("-ui-test-fast-hold") ? .milliseconds(200) : nil
    }

    /// Seconds between the echo and the output of a practice command, as over a network.
    static var replyPause: TimeInterval {
        isActive ? environment["TOTOMINAL_TEST_REPLY_PAUSE"].flatMap(TimeInterval.init) ?? 0 : 0
    }

    /// Shows the list without any key, only so that a test can take its picture.
    static var keepsHeldList: Bool {
        isActive && arguments.contains("-ui-test-keep-held-list")
    }

    /// A storage folder of its own for each launch, or one a test names so it can relaunch.
    static func storageFolder() -> URL {
        let name = environment["TOTOMINAL_TEST_STATE"] ?? UUID().uuidString
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ui-test-\(name)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    /// Forces light or dark, since a test can't rely on changing the simulator's setting.
    static var forcedStyle: UIUserInterfaceStyle? {
        guard isActive else { return nil }
        if arguments.contains("-ui-test-dark") { return .dark }
        if arguments.contains("-ui-test-light") { return .light }
        return nil
    }

    /// Stands in for Apple Intelligence, so that no test depends on the machine's model.
    static var commandModel: (any CommandModel)? {
        guard isActive, !arguments.contains("-ui-test-own-intelligence") else { return nil }
        if arguments.contains("-ui-test-no-intelligence") { return FakeCommandModel(mode: .unavailable) }
        if arguments.contains("-ui-test-failing-intelligence") { return FakeCommandModel(mode: .fails) }
        return FakeCommandModel(mode: .answers)
    }

    /// A simulator shows its on-screen keyboard now and then even while a test presses keys.
    /// With this the terminal looks as it does when a keyboard is attached to the iPad.
    static var hasKeyboardAttached: Bool {
        isActive && arguments.contains("-ui-test-keyboard-attached")
    }

    static func closeStaleWindows() {
        for session in UIApplication.shared.openSessions where session.scene == nil {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        }
    }

    static func configure(_ model: AppModel) {
        // XCTest counts UIKit's animations and sometimes misses the end of one. It then waits a
        // minute at every step for an app that is doing nothing. An iPhone's menus don't work
        // without animations, so there only the tests that need no menu ask for this.
        let still = UIDevice.current.userInterfaceIdiom == .pad && !arguments.contains("-ui-test-moving")
        if still || arguments.contains("-ui-test-still") {
            UIView.setAnimationsEnabled(false)
        }
        if arguments.contains("-ui-test-skip-onboarding") { model.settings.hasSeenOnboarding = true }
        if arguments.contains("-ui-test-key-row") { model.settings.keyRow = .always }
        // Colours stay the same at any time of day, unless a test asks for warmth.
        model.settings.comfort = .off
        if let index = arguments.firstIndex(of: "-ui-test-warmth"), index + 1 < arguments.count,
           let warmth = Double(arguments[index + 1]) {
            model.settings.comfort = .always
            model.settings.warmth = min(1, max(0, warmth))
        }
        if arguments.contains("-ui-test-sample-hosts") {
            // Made-up computers for screenshots.
            for (name, address) in [("studio", "studio.tail0000.ts.net"), ("spark", "100.64.0.10"), ("homelab", "homelab.local")] {
                _ = model.save(HostProfile(name: name, hostname: address, username: "me", auth: .none), password: "")
            }
        }
        if let port = environment["TOTOMINAL_TEST_STALE_HOST_PORT"].flatMap(Int.init),
           let other = try? SSHKeyMaterial.generateEd25519().publicKeyLine() {
            // Stands in for a server whose key changed since it was first trusted.
            model.knownHosts.trust(host: "127.0.0.1", port: port, publicKey: other)
        }
        if let text = environment["TOTOMINAL_TEST_PASTEBOARD"] {
            AppPasteboard.string = text
        }
    }
}
#endif
