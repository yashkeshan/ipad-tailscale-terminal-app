# Totominal

An open source SSH terminal for iPad and iPhone that helps you type less. It reaches your own
computers over the network the device is already on, including a VPN such as Tailscale.
Totominal is not made by or affiliated with Tailscale.

## What it does

- SSH with a password, an Ed25519 or ECDSA key made or imported on the device, a Secure
  Enclave key, or Tailscale SSH (no credential, with sign-in banners and their links)
- Tabs, split panes and several windows, each pane with its own live session. Panes can be
  arranged, enlarged and moved, and closing asks first if something is running
- Suggestions as you type: your history, likely next commands, typing slips, common commands,
  files and Git branches on the connected computer. Accepting never presses Return
- Knows which tools each computer has. AI tools such as Claude Code, Codex, Hermes Agent,
  Gemini CLI, OpenCode, aider, goose and Ollama are suggested only where they are installed
- A command assistant that searches your commands or turns a description into one with Apple
  Intelligence, on the device only. Nothing it offers is run for you
- Siri, Spotlight and Shortcuts: connect to a computer, or type a pinned command
- Guided setup for a Mac, an AI workstation, a home server or a cloud server
- 31 colour themes, light and dark, with a theme per computer, and colours that grow warmer
  in the evening
- Find, scrollback, mouse support, international text, an extra key row
- An offline practice shell that simulates a computer, so everything can be tried without one

**Not supported:** RSA keys, passphrase-protected key files, keyboard-interactive sign-in.
Suggestions pause inside full screen programs, including tmux.

## Build and install with Xcode

You need Xcode 26 or later. Nothing has to be generated or installed first.

1. Clone this repository and open `Totominal.xcodeproj`.
2. When Xcode asks about the SwiftTerm package plugin, choose **Trust & Enable**.
3. Select the **Totominal** target, open **Signing & Capabilities** and choose your **Team**.
   Automatic signing is already on and no team is committed. If the bundle identifier is
   taken under your account, change it there.
4. Pick your device or a simulator and press **Run**.

From the command line, add `-skipPackagePluginValidation` to `xcodebuild`.

To upload to App Store Connect, choose **Any iOS Device** as the destination, then
**Product > Archive** and **Distribute App**. See [docs/APP_STORE.md](docs/APP_STORE.md).

## More

- [How it is built](docs/ARCHITECTURE.md)
- [What is tested, and what isn't](docs/TESTING.md)
- [Contributing](CONTRIBUTING.md) and [security](SECURITY.md)
- [Privacy](docs/PRIVACY.md), [terms](docs/TERMS.md) and [support](docs/SUPPORT.md)

## Licence

MIT. See `LICENSE`. Third party notices are in `THIRD_PARTY_NOTICES`.
