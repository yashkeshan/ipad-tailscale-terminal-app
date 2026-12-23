import Foundation

/// The app's name and links, kept in one place.
enum AppInfo {
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Terminal"
    }

    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"

    static let identifier = Bundle.main.bundleIdentifier ?? "terminal"

    static let website = URL(string: "https://www.yashkeshan.com/products/totominal")!
    static let support = website.appending(path: "support")
    static let privacy = website.appending(path: "privacy")
    static let terms = website.appending(path: "terms")
    static let source = URL(string: "https://github.com/yashkeshan/ipad-tailscale-terminal-app")!
    /// The licence that comes with every App Store app whose developer doesn't replace it.
    static let appleLicence = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
}
