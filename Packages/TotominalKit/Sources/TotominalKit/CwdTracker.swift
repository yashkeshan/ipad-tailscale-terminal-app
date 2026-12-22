import Foundation

/// Works out the shell's working directory from what it prints. Nil when unknown, in
/// which case only absolute and `~` paths are completed.
public struct CwdTracker: Equatable, Sendable {
    public private(set) var directory: String?
    private var hasOSC7 = false

    public init() {}

    public mutating func reset() {
        self = CwdTracker()
    }

    /// `OSC 7 ; file://host/path`
    public mutating func report(url: String) {
        guard url.hasPrefix("file://") else { return }
        let rest = url.dropFirst("file://".count)
        guard let slash = rest.firstIndex(of: "/") else { return }
        let encoded = String(rest[slash...])
        let path = encoded.removingPercentEncoding ?? encoded
        guard Self.isPlausible(path) else { return }
        directory = path
        hasOSC7 = true
    }

    /// Window titles such as `user@host: ~/project`, which many default prompts set.
    public mutating func report(title: String) {
        guard !hasOSC7, let at = title.firstIndex(of: "@"), let colon = title[at...].firstIndex(of: ":") else { return }
        let user = title[..<at]
        let host = title[title.index(after: at)..<colon]
        guard !user.isEmpty, !host.isEmpty, !user.contains(" "), !host.contains(" ") else { return }
        let path = title[title.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        guard Self.isPlausible(path) else { return }
        directory = path
    }

    private static func isPlausible(_ path: String) -> Bool {
        (path.hasPrefix("/") || path == "~" || path.hasPrefix("~/"))
            && !path.unicodeScalars.contains(where: ShellText.isUnsafeScalar)
    }
}
