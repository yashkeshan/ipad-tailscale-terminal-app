import TotominalKit
import SwiftUI

/// One subject of the help, on a page of its own.
private struct HelpTopic: Identifiable {
    enum Block {
        case text(String)
        case steps([SetupStep])
        case command(String)
        /// Keys to press, and what they do.
        case keys([(keys: String, meaning: String)])
        case note(String)
    }

    let title: String
    let symbol: String
    let tone: Tone
    let blocks: [Block]
    var id: String { title }
}

struct HelpView: View {
    private static let groups: [(title: String, topics: [HelpTopic])] = [
        ("Getting connected", [
            HelpTopic(title: "Connect to a computer", symbol: "desktopcomputer", tone: .blue, blocks: [
                .text("Choose Add a computer to be taken through it, or enter its details yourself. The computer must run an SSH server."),
                .steps([
                    SetupStep("Turn on SSH on the computer. On a Mac, turn on Remote Login in System Settings > General > Sharing."),
                    SetupStep("Add it here with its name or IP address and your user name there."),
                    SetupStep("Choose how you sign in: a password, a key or Tailscale SSH."),
                    SetupStep("Check the fingerprint the first time, then connect."),
                ]),
            ]),
            HelpTopic(title: "Away from home", symbol: "network", tone: .cyan, blocks: [
                .text("Connect this device to your VPN first. With Tailscale, open the Tailscale app, then use the computer's machine name or 100.x address."),
                .note("This app is not made by or affiliated with Tailscale."),
            ]),
            HelpTopic(title: "SSH keys", symbol: "key.fill", tone: .yellow, blocks: [
                .text("A key signs you in without a password."),
                .steps([
                    SetupStep("Create a key in SSH Keys."),
                    SetupStep("Run the command shown there once on your computer."),
                    SetupStep("Choose the key for that computer here."),
                ]),
                .note("RSA keys, passphrase-protected key files and keyboard-interactive sign-in aren't supported."),
            ]),
            HelpTopic(title: "Practice shell", symbol: "graduationcap.fill", tone: .magenta, blocks: [
                .text("A simulated shell that runs entirely on this device, for trying features without a computer. Nothing you type there is executed. Type help to see its commands."),
            ]),
        ]),
        ("Working in the terminal", [
            HelpTopic(title: "Suggestions", symbol: "text.cursor", tone: .green, blocks: [
                .text("Grey text at the cursor appears when the app is fairly sure. The bar below the terminal offers up to three, each with a short reason; touch and hold one to stop it being suggested."),
                .keys([("→", "Take all of the grey text"), ("⌥→", "Take one word of it")]),
                .text("On an empty line it may offer a likely next command, which you can turn off in Settings."),
                .note("Accepting never presses Return. Suggestions pause at password prompts and inside full screen programs, including tmux."),
            ]),
            HelpTopic(title: "AI tools on your computers", symbol: "cpu.fill", tone: .cyan, blocks: [
                .text("While you're connected, the app lists the commands installed on that computer. Tools such as Claude Code, Codex, Hermes Agent, Gemini CLI, OpenCode, aider, goose and Ollama are then suggested where they are installed, with what people usually type next, such as claude --continue."),
                .text("After you go into a folder, the ones you use most are offered first. The command assistant lists them too."),
                .note("The list is read over your own connection and stays on this device."),
            ]),
            HelpTopic(title: "Command assistant", symbol: "sparkles", tone: .yellow, blocks: [
                .text("Search your history and common commands, or describe the task and ask Apple Intelligence, which runs on this device. Use types the command at the prompt; you press Return. Pin the ones you want to keep."),
                .keys([("⌘J", "Open the assistant")]),
            ]),
            HelpTopic(title: "Panes", symbol: "rectangle.split.2x1.fill", tone: .blue, blocks: [
                .text("Split with the keys below or the Split button, which can also open another computer alongside and arrange the panes. Each pane has a header with its name, a menu, an enlarge button and a close button."),
                .keys([("⌘D", "Split right"), ("⇧⌘D", "Split down"), ("⇧⌘↩", "Enlarge a pane, or show them all")]),
                .text("Drag a divider to resize, or double tap it to even the panes. Narrow windows show one pane with a switcher."),
            ]),
            HelpTopic(title: "Closing", symbol: "xmark.square.fill", tone: .magenta, blocks: [
                .text("Every tab and pane has a close button. You're asked first if a program is still running; change this in Settings, Connection and Safety."),
                .keys([("⇧⌘T", "Bring back a closed tab's layout, with new connections")]),
            ]),
            HelpTopic(title: "File suggestions on a Mac", symbol: "folder.fill", tone: .blue, blocks: [
                .text("To suggest files relative to the current folder, the app needs the shell to report that folder. Most Linux shells do. For zsh on a Mac, add this line to ~/.zshrc:"),
                .command("precmd() { printf '\\e]7;file://%s%s\\a' \"$HOST\" \"$PWD\" }"),
                .note("Absolute paths and paths starting with ~ are suggested either way."),
            ]),
        ]),
        ("Good to know", [
            HelpTopic(title: "When the device sleeps", symbol: "moon.fill", tone: .magenta, blocks: [
                .text("The system suspends apps in the background, which drops connections. Turn on Resume with tmux for a computer to keep work running there."),
            ]),
            HelpTopic(title: "What is remembered", symbol: "tray.full.fill", tone: .green, blocks: [
                .text("Your computers, settings, keys, trusted server keys, command history, pinned commands and open tabs are kept on this device and are not synced. Scrollback isn't kept."),
                .text("Connections end when the system closes the app; Resume with tmux keeps work running on the computer."),
            ]),
            HelpTopic(title: "Moving to a new device", symbol: "ipad.and.iphone", tone: .blue, blocks: [
                .text("Restoring a backup brings back your computers, settings, trusted server keys, history, pinned commands and tabs. Saved passwords and private keys stay on the old device."),
                .steps([
                    SetupStep("Type each password again."),
                    SetupStep("Delete the old keys and make new ones."),
                    SetupStep("Add them to your computers, and choose them for each computer here."),
                ]),
            ]),
            HelpTopic(title: "Siri and Spotlight", symbol: "magnifyingglass", tone: .cyan, blocks: [
                .text("Ask Siri to connect to a computer, open the practice shell, suggest a command or type a pinned one. Only the names of your computers and your pinned commands are shared, and no command is ever run for you."),
                .note("You can turn this off in Settings."),
            ]),
            HelpTopic(title: "Comfortable colours", symbol: "sunset.fill", tone: .yellow, blocks: [
                .text("In the evening the colours grow a little warmer, following sunset in your time zone without using your location. Change this or turn it off in Settings, Appearance."),
            ]),
        ]),
    ]

    var body: some View {
        List {
            Section { GuidedSetupRow(id: "help-guided-setup") }.themedRows()
            ForEach(Self.groups, id: \.title) { group in
                Section {
                    ForEach(group.topics) { topic in
                        NavigationLink {
                            HelpTopicPage(topic: topic)
                        } label: {
                            RowLabel(title: topic.title, symbol: topic.symbol, tone: topic.tone)
                        }
                        .accessibilityIdentifier("help-\(topic.title)")
                    }
                } header: {
                    GroupTitle(group.title)
                }
                .themedRows()
            }
            Section {
                NavigationLink {
                    ShortcutsView()
                } label: {
                    RowLabel(title: "Keyboard Shortcuts", symbol: "command", tone: .magenta)
                }
                WebLinkRow(
                    title: "Get Support", symbol: "envelope.fill", tone: .green, url: AppInfo.support,
                    id: "page-link-support")
            } header: {
                GroupTitle("More")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Help")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct HelpTopicPage: View {
    @Environment(\.appTheme) private var theme
    let topic: HelpTopic

    var body: some View {
        ReadingPage {
            VStack(alignment: .leading, spacing: 14) {
                IconTile(symbol: topic.symbol, tone: topic.tone, size: 48)
                Text(topic.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            }
            ForEach(Array(topic.blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .text(let text): Text(text).lineSpacing(3)
                case .steps(let steps): Card { NumberedSteps(steps: steps) }
                case .command(let command): CopyableCommand(command: command)
                case .keys(let keys): Card { keyList(keys) }
                case .note(let text):
                    Label {
                        Text(text)
                    } icon: {
                        Image(systemName: "info.circle").accentText()
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color(theme.secondaryText))
                }
            }
        }
        .navigationTitle(topic.title)
    }

    private func keyList(_ keys: [(keys: String, meaning: String)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(keys, id: \.keys) { entry in
                HStack(spacing: 12) {
                    Text(entry.meaning).frame(maxWidth: .infinity, alignment: .leading)
                    KeyCaps(entry.keys)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}
