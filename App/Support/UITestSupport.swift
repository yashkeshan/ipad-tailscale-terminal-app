#if DEBUG
import Foundation

/// Hooks for the UI tests. Compiled only into debug builds.
enum UITestSupport {
    static var isActive: Bool {
        ProcessInfo.processInfo.arguments.contains("-ui-testing")
    }

    /// An empty storage folder for this launch, so tests never see each other's data.
    static func freshStorage() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ui-test-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }
}
#endif
