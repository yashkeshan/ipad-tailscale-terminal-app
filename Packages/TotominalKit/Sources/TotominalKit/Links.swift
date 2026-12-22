import Foundation

/// Finds web links in text from a server, such as a Tailscale SSH check-mode banner.
/// Only `http` and `https` are offered; the text is untrusted.
public enum BannerLinks {
    public static func find(in text: String) -> [URL] {
        var result: [URL] = []
        for word in text.split(whereSeparator: { $0.isWhitespace || "\"'<>`|".contains($0) || $0.unicodeScalars.contains(where: { $0.value < 32 }) }) {
            guard let start = word.range(of: "https://", options: .caseInsensitive)
                    ?? word.range(of: "http://", options: .caseInsensitive) else { continue }
            var candidate = String(word[start.lowerBound...])
            while let last = candidate.last, ".,;:!?)]}".contains(last) { candidate.removeLast() }
            guard let url = URL(string: candidate), isOpenable(url), !result.contains(url) else { continue }
            result.append(url)
        }
        return result
    }

    public static func isOpenable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return false }
        return url.host?.isEmpty == false
    }

    /// Removes control characters other than newlines, so a banner can be shown in the UI.
    public static func displayText(_ banner: String) -> String {
        var out = String.UnicodeScalarView()
        for scalar in banner.unicodeScalars where scalar == "\n" || !ShellText.isUnsafeScalar(scalar) {
            out.append(scalar)
        }
        return String(out).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
