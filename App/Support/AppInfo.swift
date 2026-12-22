import Foundation

/// The app's name and links, kept in one place.
enum AppInfo {
    static var name: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Terminal"
    }

    static let identifier = Bundle.main.bundleIdentifier ?? "terminal"
}
