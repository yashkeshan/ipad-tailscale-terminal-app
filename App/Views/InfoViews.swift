import TotominalKit
import SwiftUI

private struct TextPage: View {
    let title: String
    let sections: [(String, String)]
    var link: (title: String, url: URL)?
    var action: (title: String, run: @MainActor () -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let action {
                    Button(action.title, action: action.run)
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("help-guided-setup")
                }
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
    @Environment(\.startGuidedSetup) private var startGuidedSetup

    private static let keyboardSummary: String = {
        let list = Shortcuts.all.compactMap { shortcut in shortcut.keys.map { "\($0.symbols) \(shortcut.title)" } }
        return list.joined(separator: " · ") + "\nPress ⌘/ to see them all, with the keys that go to the shell."
    }()

    var body: some View {
        TextPage(title: "Help", sections: [
            ("Connecting", "Add a computer with its name or IP address, your user name and how you sign in, or choose Guided setup to be taken through it. The computer must run an SSH server. On a Mac, turn on Remote Login in System Settings > General > Sharing."),
            ("Reaching computers away from home", "Connect this device to your VPN first. With Tailscale, open the Tailscale app, then use the computer's machine name or 100.x address. This app is not made by or affiliated with Tailscale."),
            ("Keys", "Generate a key in Keys, then run the shown command once on your computer. RSA keys, passphrase-protected key files and keyboard-interactive sign-in aren't supported."),
            ("Suggestions", "Grey text at the cursor appears when the app is fairly sure. Press → to take it all, or ⌥→ to take one word. The bar below the terminal offers up to three, each with a short reason; touch and hold one to stop it being suggested. On an empty line it may offer a likely next command, which you can turn off in Settings. Accepting never presses Return. Suggestions pause at password prompts and inside full screen programs, including tmux."),
            ("Command assistant", "Press ⌘J or tap the sparkle button. Search your history and common commands, or describe the task and ask Apple Intelligence, which runs on this device. Use types the command at the prompt; you press Return. Pin the ones you want to keep."),
            ("Panes", "Split with ⌘D or ⇧⌘D, or with the Split button, which can also open another computer alongside and arrange the panes. Each pane has a header with its name, a menu, an enlarge button (⇧⌘↩) and a close button. Drag a divider to resize, or double tap it to even the panes. Narrow windows show one pane with a switcher."),
            ("Closing", "Every tab and pane has a close button. You're asked first if a program is still running; change this in Settings, Ask before closing. Reopen Closed Tab (⇧⌘T) brings a tab's layout back with new connections."),
            ("Siri and Spotlight", "Ask Siri to connect to a computer, open the practice shell, suggest a command or type a pinned one. Only the names of your computers and your pinned commands are shared, and no command is ever run for you. You can turn this off in Settings."),
            ("Comfortable colours", "In the evening the colours grow a little warmer, following sunset in your time zone without using your location; change or turn this off in Settings."),
            ("File suggestions on a Mac", "To suggest files relative to the current folder, the app needs the shell to report that folder. Most Linux shells do. For zsh on a Mac, add this line to ~/.zshrc:\nprecmd() { printf '\\e]7;file://%s%s\\a' \"$HOST\" \"$PWD\" }\nAbsolute paths and paths starting with ~ are suggested either way."),
            ("What is remembered", "Your computers, settings, keys, trusted server keys, command history, pinned commands and open tabs are kept on this device and are not synced. Scrollback isn't kept. Connections end when the system closes the app; Resume with tmux keeps work running on the computer."),
            ("Moving to a new iPad", "Restoring a backup brings back your computers, settings, trusted server keys, history, pinned commands and tabs. Saved passwords and private keys stay on the old device: type each password again, and for keys, delete the old ones, make new ones, add them to your computers and choose them for each computer."),
            ("Practice shell", "A simulated shell that runs entirely on this device, for trying features without a computer. Nothing you type there is executed. Type help to see its commands."),
            ("Keyboard", Self.keyboardSummary),
            ("When the device sleeps", "The system suspends apps in the background, which drops connections. Turn on Resume with tmux for a computer to keep work running there."),
        ], action: startGuidedSetup.map { ("Guided setup", $0) })
    }
}

/// The same text as docs/PRIVACY.md.
struct PrivacyView: View {
    var body: some View {
        TextPage(title: "Privacy", sections: [
            ("No data collected", "Totominal is an SSH terminal for iPad and iPhone. It has no accounts, analytics, advertising or tracking. The developer collects no data from the app."),
            ("What stays on your device", "Computers, settings, open tabs, trusted server keys, command history and pinned commands are stored in the app's private storage. They are included in your device backups. Nothing is synced between devices, and scrollback isn't saved.\n\nPrivate keys, and passwords you choose to save, are kept in the system Keychain. They can be read only on this device while it is unlocked, and are not synced to iCloud.\n\nCommand history helps the app suggest commands. Lines that look like they contain a password, token or other secret are left out, as are destructive commands. No filter is perfect, so you can clear the history at any time in Settings."),
            ("What leaves your device", "Only the SSH connections you make to the computers you add. To suggest file names, commands and Git branches, the app lists them on that computer over the same connection. The results are not sent anywhere else.\n\nIf a computer shows a web link and you tap it, the link opens in your browser.\n\nYour network or VPN provider, and the computers you connect to, have their own policies."),
            ("Apple Intelligence and Siri", "The command assistant uses Apple's model on this device only. It is given your question and, when known, the current folder's name and the kind of system, never terminal output, passwords or addresses. If Siri and Spotlight is on, the system is told the names of your computers so you can find and ask for them, and Shortcuts can list your pinned commands. Turning it off removes them."),
            ("Removing your data", "Delete computers, keys and pinned commands in the app, and clear history in Settings. If you delete the app, the system may keep its Keychain items. Totominal erases any left over if you install it again."),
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
