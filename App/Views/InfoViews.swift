import TotominalKit
import SwiftUI

private struct TextPage: View {
    let title: String
    let sections: [(String, String)]
    var link: (title: String, url: URL)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(sections, id: \.0) { heading, text in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(heading).font(.headline)
                        Text(text).textSelection(.enabled)
                    }
                    .accessibilityElement(children: .combine)
                }
                if let link {
                    Link(link.title, destination: link.url)
                        .accessibilityIdentifier("page-link")
                }
            }
            .padding()
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themedPage()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpView: View {
    private static let keyboardSummary: String = {
        let list = Shortcuts.all.compactMap { shortcut in shortcut.keys.map { "\($0.symbols) \(shortcut.title)" } }
        return list.joined(separator: " · ") + "\nPress ⌘/ to see them all, with the keys that go to the shell."
    }()

    var body: some View {
        TextPage(title: "Help", sections: [
            ("Connecting", "Add a host with its name or IP address, your user name and how you sign in. The computer must run an SSH server. On a Mac, turn on Remote Login in Sharing settings."),
            ("Reaching computers away from home", "Connect this device to your VPN first. With Tailscale, open the Tailscale app, then use the computer's machine name or 100.x address. This app is not made by or affiliated with Tailscale."),
            ("Keys", "Generate a key in Keys, then run the shown command once on your computer. RSA keys, passphrase-protected key files and keyboard-interactive sign-in aren't supported."),
            ("Suggestions", "Grey text at the cursor is the top suggestion: press Right Arrow to take it, or tap any suggestion below the terminal. Accepting never presses Return. Suggestions pause at password prompts and inside full screen programs, including tmux."),
            ("File suggestions on a Mac", "To suggest files relative to the current folder, the app needs the shell to report that folder. Most Linux shells do. For zsh on a Mac, add this line to ~/.zshrc:\nprecmd() { printf '\\e]7;file://%s%s\\a' \"$HOST\" \"$PWD\" }\nAbsolute paths and paths starting with ~ are suggested either way."),
            ("What is remembered", "Your computers, settings, keys, trusted server keys, command history and open tabs are kept on this device and are not synced. Scrollback isn't kept. Connections end when the system closes the app; Resume with tmux keeps work running on the computer."),
            ("Moving to a new iPad", "Restoring a backup brings back your computers, settings, trusted server keys, history and tabs. Saved passwords and private keys stay on the old device: type each password again, and for keys, delete the old ones, make new ones, add them to your computers and choose them for each host."),
            ("Practice shell", "A simulated shell that runs entirely on this device, for trying features without a computer. Nothing you type there is executed. Type help to see its commands."),
            ("Keyboard", Self.keyboardSummary),
            ("When the device sleeps", "The system suspends apps in the background, which drops connections. Turn on Resume with tmux for a host to keep work running there."),
        ])
    }
}

/// The same text as docs/PRIVACY.md.
struct PrivacyView: View {
    var body: some View {
        TextPage(title: "Privacy", sections: [
            ("No data collected", "Totominal is an SSH terminal for iPad and iPhone. It has no accounts, analytics, advertising or tracking. The developer collects no data from the app."),
            ("What stays on your device", "Hosts, settings, open tabs, trusted host keys and command history are stored in the app's private storage. They are included in your device backups. Nothing is synced between devices, and scrollback isn't saved.\n\nPrivate keys, and passwords you choose to save, are kept in the system Keychain. They can be read only on this device while it is unlocked, and are not synced to iCloud.\n\nCommand history helps the app suggest commands. Lines that look like they contain a password, token or other secret are left out, as are destructive commands. No filter is perfect, so you can clear the history at any time in Settings."),
            ("What leaves your device", "Only the SSH connections you make to the computers you add. To suggest file names, commands and Git branches, the app lists them on that computer over the same connection. The results are not sent anywhere else.\n\nIf a computer shows a web link and you tap it, the link opens in your browser.\n\nYour network or VPN provider, and the computers you connect to, have their own policies."),
            ("Removing your data", "Delete hosts and keys in the app, and clear history in Settings. If you delete the app, the system may keep its Keychain items. Totominal erases any left over if you install it again."),
            ("Apple", "If you have chosen to share analytics with app developers in your device settings, Apple may give the developer crash reports and usage statistics. Apple's privacy policy covers these."),
            ("Children", "The app is a general-purpose tool and collects no data from anyone, including children."),
            ("Changes and questions", "Changes to this policy are published with the source code, where its history is public. For questions, open an issue. Issues are public, so please don't include passwords, keys or private addresses."),
        ], link: ("Questions", URL(string: "https://github.com/yashkeshan/ipad-tailscale-terminal-app/issues")!))
    }
}

struct AboutView: View {
    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        TextPage(title: "About", sections: [
            (AppInfo.name, "An open source SSH terminal for iPad and iPhone. Version \(version)."),
            ("Source code", "github.com/yashkeshan/ipad-tailscale-terminal-app, under the MIT License."),
            ("Trademarks", "This app is not made by or affiliated with Tailscale."),
        ])
    }
}

/// The licence texts of the code and themes built into the app.
struct AcknowledgementsView: View {
    @State private var paragraphs: [String] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    Text(paragraph)
                        .font(.footnote)
                        .textSelection(.enabled)
                }
            }
            .padding()
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .themedPage()
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard let url = Bundle.main.url(forResource: "ThirdPartyLicenses", withExtension: "txt"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return }
            paragraphs = text.components(separatedBy: "\n\n")
        }
    }
}

struct OnboardingView: View {
    let openPractice: () -> Void
    let finish: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Welcome to \(AppInfo.name)").font(.largeTitle.bold())
                row("network", "Your computers, your network", "Connect over your home network or your own VPN, such as Tailscale.")
                row("key", "Keys stay on this device", "Create a key here, or sign in with a password or Tailscale SSH.")
                row("sparkles", "Try it offline", "The practice shell is simulated, so you can explore everything now.")
                VStack(spacing: 12) {
                    Button {
                        openPractice()
                        finish()
                    } label: {
                        ProminentLabel("Try the Practice Shell")
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("onboarding-practice")
                    Button("Get Started", action: finish)
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("onboarding-done")
                }
                .frame(maxWidth: .infinity)
            }
            .padding(32)
        }
        .themedPage()
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(detail)
            }
        }
    }
}
