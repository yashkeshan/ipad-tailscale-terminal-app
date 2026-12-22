import TotominalKit
import SwiftUI

private struct TextPage: View {
    let title: String
    let sections: [(String, String)]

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
            }
            .padding()
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HelpView: View {
    var body: some View {
        TextPage(title: "Help", sections: [
            ("Connecting", "Add a host with its name or IP address, your user name and how you sign in. The computer must run an SSH server. On a Mac, turn on Remote Login in Sharing settings."),
            ("Reaching computers away from home", "Connect this device to your VPN first. With Tailscale, open the Tailscale app, then use the computer's machine name or 100.x address. This app is not made by or affiliated with Tailscale."),
            ("Keys", "Generate a key in Keys, then run the shown command once on your computer. RSA keys, passphrase-protected key files and keyboard-interactive sign-in aren't supported."),
            ("Suggestions", "Grey text at the cursor is the top suggestion: press Right Arrow to take it, or tap any suggestion below the terminal. Accepting never presses Return. Suggestions pause at password prompts and inside full screen programs, including tmux."),
            ("File suggestions on a Mac", "To suggest files relative to the current folder, the app needs the shell to report that folder. Most Linux shells do. For zsh on a Mac, add this line to ~/.zshrc:\nprecmd() { printf '\\e]7;file://%s%s\\a' \"$HOST\" \"$PWD\" }\nAbsolute paths and paths starting with ~ are suggested either way."),
            ("Practice shell", "A simulated shell that runs entirely on this device, for trying features without a computer. Nothing you type there is executed. Type help to see its commands."),
            ("Keyboard", "⌘T new tab · ⌘N new window · ⌘W close pane · ⌘D split right · ⇧⌘D split down · ⌘] next pane · ⇧⌘] next tab · ⌘1–9 pick a tab · ⌘F find · ⌘K clear · ⌘+ and ⌘− text size · ⌘, settings"),
            ("When the device sleeps", "The system suspends apps in the background, which drops connections. Turn on Resume with tmux for a host to keep work running there."),
        ])
    }
}

struct PrivacyView: View {
    var body: some View {
        TextPage(title: "Privacy", sections: [
            ("No data collected", "This app has no accounts, analytics, advertising or tracking, and its developer receives nothing from it."),
            ("What stays on your device", "Hosts, settings, trusted host keys and command history are stored on this device. Passwords (only if you choose to save them) and private keys are kept in the Keychain, readable only on this device while it is unlocked."),
            ("What leaves your device", "Only the SSH connections to the computers you add. To suggest file names, commands and branches, the app lists them on that computer over the same connection."),
            ("Removing your data", "Delete hosts and keys in the app, clear history in Settings, or delete the app."),
        ])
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

struct AcknowledgementsView: View {
    var body: some View {
        TextPage(title: "Acknowledgements", sections: [
            ("SwiftTerm", "Terminal emulation by Miguel de Icaza and contributors. MIT License."),
            ("SwiftNIO, SwiftNIO SSH, Transport Services, Swift Crypto", "Apple Inc. and the SwiftNIO project authors. Apache License 2.0."),
            ("Colour themes", "From the iTerm2-Color-Schemes collection by Mark Badolato and the theme authors. MIT License."),
        ])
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
                    Button("Try the Practice Shell") {
                        openPractice()
                        finish()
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
    }

    private func row(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(title).font(.headline)
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }
}
