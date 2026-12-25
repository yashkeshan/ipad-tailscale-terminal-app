# Totominal

An open source SSH terminal for iPhone and iPad. Get a long command right on a small keyboard, switch between hosts and keep the final keystroke in your hands.

[App overview](https://www.yashkeshan.com/products/totominal) · [Build with Xcode](#build-and-install-with-xcode) · [Contribute](CONTRIBUTING.md) · [Report a security issue](SECURITY.md)

## Try it without a server

After building the app, open the offline practice shell. Start typing a command and accept a suggestion. You can still edit the line before pressing Return. Try opening a second pane to see how sessions stay separate.

For a live session, your device needs a network route to a computer you control. That can be your home network or a VPN such as Tailscale. Totominal is independent of Tailscale.

## Where to contribute

- **Command completion** — Found a suggestion that is awkward on a touchscreen? Share a short example with fictional paths, what you typed and what you expected.
- **Core behavior** — Start in [TotominalKit](Packages/TotominalKit). Include a focused test with a change to completion or session handling.
- **Interface and accessibility** — For layout or keyboard issues, include the device, OS version and whether you used touch or a hardware keyboard. Omit credentials, hostnames and private terminal output.

Read the [contributor guide](CONTRIBUTING.md) for local testing and the [test coverage notes](docs/TESTING.md) for what runs on Linux and in the simulator.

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

The code is under the [Apache License 2.0](LICENSE). The name and icon are not: see
[TRADEMARKS.md](TRADEMARKS.md) and [NOTICE](NOTICE). Third party notices are in
`THIRD_PARTY_NOTICES`. Copies released earlier under the MIT License stay under it.
