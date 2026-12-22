#if DEBUG
import TotominalKit
import UIKit

/// Hooks for the UI tests. Compiled only into debug builds.
@MainActor
enum UITestSupport {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing")
    }

    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    private static var environment: [String: String] { ProcessInfo.processInfo.environment }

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

    static func closeStaleWindows() {
        for session in UIApplication.shared.openSessions where session.scene == nil {
            UIApplication.shared.requestSceneSessionDestruction(session, options: nil, errorHandler: nil)
        }
    }

    static func configure(_ model: AppModel) {
        if arguments.contains("-ui-test-skip-onboarding") { model.settings.hasSeenOnboarding = true }
        if arguments.contains("-ui-test-key-row") { model.settings.keyRow = .always }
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
            AppPasteboard.current.string = text
        }
    }
}
#endif
