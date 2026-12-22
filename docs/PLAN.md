# Totominal: implementation plan

**Totominal** is an open-source SSH terminal for iPad. The icon is an
anglerfish whose glowing lure is a terminal cursor: a light in the deep that leads
you to your machines.

## 1. What we are building

A native iPad terminal that reaches the user's own computers over whatever network
the iPad is already on. Most users will have the Tailscale app connected, so hosts
are MagicDNS names (`spark`, `studio.tail1234.ts.net`) or `100.x` / `fd7a:` addresses.

### In scope for 1.0

| Area | Must work |
| --- | --- |
| Connect | SSH by password, by on-device key, and by `none` auth (Tailscale SSH), including auth banners with tappable check-mode links |
| Terminal | Full xterm emulation, true colour, mouse, IME, scrollback, find, copy/paste, resize, links |
| Parallel work | Tabs, split panes, and several windows, each pane with its own live session |
| Completion | Inline ghost text plus a suggestion bar: history, command catalogue, remote paths, remote command names, git branches |
| Themes | One theme colours the whole app, not only the terminal. At least 20 popular schemes, light and dark |
| Practice shell | Offline simulated shell so anyone, including App Review, can try every feature without a server |
| Store readiness | Privacy manifest, privacy policy, review notes, icon, screenshots, accessibility |

### Out of scope (user decision; do not add)

- No Tailscale SDK, `tsnet`, Tailscale API, device import or VPN code. The user brings
  their own connection. This also keeps us clear of guideline 5.4 (VPN apps).
- No AI chat, no model API client, no port-forward UI, no SFTP browser, no snippets.
  Local-AI users are served by the terminal and by catalogue entries such as `ollama`.
- No analytics, accounts, ads, in-app purchase or `URLSession` use of any kind.

## 2. Stack (latest available, verified 2026-12-22)

| Piece | Choice | Note |
| --- | --- | --- |
| IDE / SDK | Xcode 27.2, iPadOS 27 SDK | GitHub runner label `xcode-27`; select `/Applications/Xcode_27.2.app`. 27.3 is a release candidate, so not used |
| Language | Swift 6.4, language mode 6, complete concurrency checking | |
| Deployment target | iPadOS 26.0 | First release with Liquid Glass, so no fallback UI. Gate any iPadOS 27-only API with `#available` |
| Device family | iPad only (`TARGETED_DEVICE_FAMILY = 2`) | All orientations, resizable, multiple scenes |
| UI | SwiftUI + Observation (`@Observable`); UIKit only to host the terminal view | |
| Emulator | SwiftTerm, `exact: "1.99.6"` | The 2.0 API line. Thread-safe snapshots, Swift 6 mode |
| SSH | `apple/swift-nio-ssh` 0.15.5+, `swift-nio`, `swift-nio-transport-services` | Network.framework on Apple platforms, NIOPosix on Linux tests |
| Crypto | CryptoKit through swift-crypto; Secure Enclave | No bundled non-Apple ciphers |
| Tests | Swift Testing for packages, XCUITest for the app | |

Commit `Package.resolved`.

### Facts already proven by spikes (do not re-litigate)

1. swift-nio-ssh connects to OpenSSH 9.6 on `127.0.0.1`. When `none` is refused it calls
   `nextAuthenticationType` again with the methods the server really accepts.
2. swift-nio-ssh completes Tailscale-style `none` auth against Tailscale's own
   `cmd/ssh-auth-none-demo`. Banners arrive as `NIOUserAuthBannerEvent` on the *parent*
   channel pipeline, before auth finishes. `UserAuthSuccessEvent` follows.
3. swift-nio-ssh does **not** support RSA keys or keyboard-interactive. Say so clearly in
   the UI; never fail with a generic error.
4. SwiftTerm 1.99.x removed `getTerminal()`; `TerminalView.terminal` is internal. Use the
   public copies: `terminalContentSnapshot(region:kind:)` (`cursorRow`, `cursorColumn`,
   `rows`, `liveTopRow`, `inputState.isAlternateBuffer`), `terminalInputStateSnapshot()`,
   `observeOscEvents(codes:_:)`, `caretFrame`, `controlModifier`, `metaModifier`,
   `pasteText(_:)`, `feed(byteArray:)`, `send(data:)`, `installColors(_:)`, `findNext`.
   Never call these inside a delegate callback that holds the terminal lock.
5. `HeadlessTerminal` runs on Linux with the same snapshot type, so completion tracking
   can be tested here against a real emulator.
6. SwiftTerm ships a build-tool plugin. `xcodebuild` needs `-skipPackagePluginValidation`,
   and the README must tell contributors to choose "Trust & Enable" in Xcode.

Spike sources, for reference only: `/tmp/claude-0/s/952914249145/scratchpad/spike`,
`.../stspike`. Library sources to read instead of guessing: `/home/user/ref/SwiftTerm`,
`/home/user/ref/swift-nio-ssh`.

## 3. Layout

```
totominal/
  Totominal.xcodeproj/            hand-written, PBXFileSystemSynchronizedRootGroup, shared scheme
  App/                         iPad target (SwiftUI)
  TotominalUITests/
  Packages/TotominalKit/
    Sources/TotominalKit/         pure Swift: models, completion, themes, practice shell, key files
    Sources/TotominalSSH/         SwiftNIO SSH transport
    Tests/
  scripts/                     test-linux.sh, test-sshd.sh, import-themes.py, render-icon.py
  docs/                        PLAN, ARCHITECTURE, PRIVACY, SUPPORT, APP_STORE
  .github/workflows/ci.yml
  README LICENSE(MIT) CONTRIBUTING SECURITY THIRD_PARTY_NOTICES
```

Everything that can live in `TotominalKit` or `TotominalSSH` must, because that is the code we
can run here. The app target stays thin.

Bundle ID `io.github.yashkeshan.totominal`. No signing team is committed.

## 4. Core contracts

```swift
public protocol TerminalTransport: Sendable {
    var events: AsyncStream<TransportEvent> { get }   // state, output bytes, banner, exit
    func start(size: TerminalSize) async throws
    func write(_ bytes: [UInt8])
    func resize(_ size: TerminalSize)
    func probe(_ probe: ReadOnlyProbe) async throws -> ProbeResult
    func close() async
}
```

`SSHTransport` and `PracticeTransport` both conform, so the UI has one code path.

- One SSH connection per pane. Simple, isolated, and avoids the server's `MaxSessions`.
- `ReadOnlyProbe` is a closed enum: `.listDirectory(path)`, `.commandNames`,
  `.gitBranches(directory)`. Each case renders one fixed, POSIX-quoted, read-only command,
  run on a second exec channel with a 2 s timeout and an output cap. **No API accepts a
  free-form side-channel command.**
- Session states: `idle, connecting, verifyingHost, authenticating(banner), connected,
  disconnected(reason)`. Every failure maps to a specific, human sentence with a next step
  (name not found: "Is Tailscale connected?"; refused; timeout; auth rejected with the
  methods the server accepts; unsupported key).
- Keepalive and prompt dead-peer detection. Reconnect keeps the pane and its scrollback.
- Optional per host "Resume with tmux": starts `tmux new-session -A -s <name>` so work
  survives iPadOS suspending the app. Use `beginBackgroundTask` for the short grace period.
  Never abuse audio, location or VoIP background modes (2.5.4).

### Host identity

Trust on first use, with the SHA-256 fingerprint shown before the user accepts. A changed
key **blocks** the connection, shows both fingerprints, and needs an explicit destructive
action to replace. Known hosts are keyed by host and port.

### Credentials

- Keys: Ed25519 in the Keychain, or P-256 generated inside the Secure Enclave.
- Keychain class `WhenUnlockedThisDeviceOnly`; nothing syncs; passwords saved only on opt-in.
- Import unencrypted OpenSSH Ed25519/ECDSA keys. Detect passphrase-protected and RSA files
  and explain; offer to generate a key instead. We do not bundle bcrypt/Blowfish, which keeps
  export compliance to OS-provided cryptography.
- "Copy public key" and a copyable one-line `authorized_keys` install command.
- Never log secrets. No secret in any `description`, error or crash message.

## 5. Completion

This is the feature that sets the app apart, so it gets the most tests.

**Tracking the line.** `LineTracker` works from the emulator screen, not from keystrokes:

1. When the user first types after Enter, Ctrl-C or connect, record the cursor position as
   the anchor. If OSC 133 `B` arrives, use that position instead.
2. After each screen update, the input is the text between anchor and cursor, joined across
   wrapped rows. Shell history (Up), Ctrl-R and the shell's own Tab all stay correct.
3. Suspend when: alternate buffer is active, the anchor scrolled away, the cursor moved
   before the anchor, or typed characters are **not echoed** (password prompts). Unechoed
   input is never stored, shown or suggested.

**Sources**, merged by one ranker (exact prefix, then recency and frequency, then fuzzy):
history per host; a bundled JSON catalogue; remote paths; remote command names; git branches.
The catalogue covers everyday Unix, git, docker, kubectl, tmux, systemctl, brew, apt, python,
uv, conda and local-AI tools: `ollama`, `lms`, `vllm`, `llama-server`, `mlx_lm`, `hf`,
`nvidia-smi`, `nvtop`, `tailscale`. Every entry has a short description.

**Lexer.** Handles quotes, escapes, `|`, `&&`, `||`, `;`, `$(`, `sudo`, `env`, and leading
`VAR=x`, so completion works mid-pipeline.

**Accepting.** Right Arrow at end of line takes the ghost text; tapping a chip takes that
item. Tab always goes to the shell. Accepting never sends Return.

**Safety rules (each needs a test).**

- Candidates come from remote file names, so they are hostile input. Drop any candidate
  containing control characters or newlines; shell-quote the rest.
- Lines matching destructive patterns are never offered as ghost text or stored.
- Lines that look like they contain secrets, or start with a space, are never stored.
- Multi-line paste asks first, showing the text. Bracketed paste is used when enabled.

## 6. Themes and design

`AppTheme` = 16 ANSI colours, background, foreground, cursor, selection, plus derived chrome
roles (accent, surface, secondary text, warning). Derived roles must meet WCAG AA against
their surface; a test checks every theme.

Import exact values with `scripts/import-themes.py` from `mbadolato/iTerm2-Color-Schemes`
(MIT, `ghostty/` directory) into JSON, with attribution. Never type palettes from memory.

Set: Midnight Zone (ours, default dark), Sunlit Zone (ours, default light), Catppuccin
Mocha / Macchiato / Frappe / Latte, Dracula, Nord, Gruvbox Dark / Light, TokyoNight /
Storm / Day, Rose Pine / Moon / Dawn, iTerm2 Solarized Dark / Light, Atom One Dark / Light,
Kanagawa Wave, Everforest Dark Med / Light Med, GitHub Dark / Light Default, Night Owl, Ayu
Mirage, Monokai Classic.

Settings has a gallery with live previews, "match system appearance" with separate light and
dark picks, and a per-host override that tints that host's tabs, so production is easy to tell apart.

### Design rules from Apple

Read from Apple's documentation on 2026-12-22. Names in code style are the APIs to use.

**Glass is for controls that float above content, never for the content.**

- The terminal surface is always an opaque theme colour. No glass or material behind text.
- Sidebar, toolbar, sheets, popovers and alerts get glass from the system. Add no custom
  backgrounds to them; that breaks the scroll edge effect.
- Custom glass goes in exactly two places: the tab strip and the bottom bar (suggestions and
  key row). Use `glassEffect(.regular.interactive(), in:)` inside one `GlassEffectContainer`
  each. Buttons use `.buttonStyle(.glass)`, with `.glassProminent` for the one main action.
- `.regular` glass only. Never `.clear`, never glass on glass. Animate chip and tab changes
  with `glassEffectID(_:in:)`.
- Attach custom bars with `safeAreaBar(edge:)` so terminal content meets them cleanly.
- `tint` marks prominence (selected tab, per-host colour). It is not decoration.
- Corners follow their container with `ConcentricRectangle`.

**Windows.** Use the system window controls and respect safe areas around them. Support any
size and continuous resize; coalesce PTY resize messages while dragging. Use
`NavigationSplitView`, collapse to one pane when narrow, and restore tabs and panes with the
scene. Restored panes show "Reconnect" rather than silently logging in.

**Menu bar.** Order: File, Edit, View, Shell (ours), Window, Help. Same items always, disabled
when unavailable, never hidden. Close Tab and Close Window are separate items. Every menu
action also exists in the UI, because full-screen apps hide the menu bar. Cmd-, opens
Settings and Cmd-? opens Help.

**Keys belong to the shell.** Never bind Control-letter, Esc or Tab to an app command.

**Accessibility.** Check Reduce Transparency (solid bars), Increase Contrast, Reduce Motion,
Dynamic Type in chrome, VoiceOver labels on every icon button, Full Keyboard Access, and
44 pt touch targets. Theme picks must supply legible roles in all of these.

**iPadOS 27 additions** worth using behind `#available`: `ToolbarOverflowMenu`,
`visibilityPriority(_:)`, `reorderable()` for tab order. Do not use an API you cannot find in
the SDK or Apple's documentation.

### Windows, menus and keys

Mac parity through SwiftUI `commands`, which also fills the iPadOS menu bar:

| Action | Key | Action | Key |
| --- | --- | --- | --- |
| New tab | Cmd-T | Split right / down | Cmd-D / Shift-Cmd-D |
| New window | Cmd-N | Next / previous pane | Cmd-] / Cmd-[ |
| Close pane or tab | Cmd-W | Tab 1 to 9 | Cmd-1 to Cmd-9 |
| Next / previous tab | Shift-Cmd-] / [ | Find, next, previous | Cmd-F, Cmd-G, Shift-Cmd-G |
| Clear | Cmd-K | Bigger / smaller / reset text | Cmd-+ / Cmd-- / Cmd-0 |

An on-screen key row gives Esc, Ctrl, Alt, Tab, arrows and `| ~ / -` when no hardware
keyboard is attached. Ctrl and Alt are sticky for one key.

A pane's `TerminalView` belongs to its session object, not to the SwiftUI view tree, so
switching tabs never loses the buffer or stops output.

## 7. Icon

Layered vector art, generated by `scripts/render-icon.py`, no text, no Tailscale or Apple marks:

- Back: vertical gradient from deep teal to near-black.
- Middle: a rounded, friendly anglerfish in profile, facing right, big eye, small underbite.
- Front: a sturdy lure stalk arcs forward and ends in a solid block cursor, warm amber.

Apple's icon rules: 1024 x 1024 square, unmasked SVG layers, at most four groups, filled
shapes with crisp edges, no thin lines, and **no baked-in glow, blur, shadow or highlight**.
The system adds those. Provide default, dark and mono appearances.

It must read at 29 pt: silhouette plus one bright cursor. Ship an Icon Composer
`AppIcon.icon`; if `actool` rejects it, fall back to an asset-catalog icon with light, dark and
tinted variants, and say so in the hand-back.

## 8. App Store rules we design for

| Rule | What we do |
| --- | --- |
| 2.1(a) demo access | Practice shell, plus precise review notes. Reviewers cannot reach a user's machine |
| 2.3.1(a) no hidden features | Practice shell documented in-app and in notes. Test hooks compile only in `DEBUG` |
| 2.3.7 metadata | "Tailscale" stays out of name, subtitle and keywords. Plain "works with your existing VPN" wording and a non-affiliation line |
| 2.5.1, 2.5.2 | Public APIs only. Nothing downloads or runs code on the iPad |
| 2.5.4 | No background modes |
| 2.5.5 | IPv6 literals and IPv6-only networks work |
| 4.2, 4.3 | Not a generic SSH clone: screen-aware completion, app-wide themes, native windowing |
| 5.1.1 | Privacy policy in app and repo. No data collected, no tracking |
| Privacy manifest | `PrivacyInfo.xcprivacy`, UserDefaults reason `CA92.1`; audit dependencies |
| Local network | `NSLocalNetworkUsageDescription`, for hosts on the same LAN |
| Export compliance | Leave `ITSAppUsesNonExemptEncryption` unset and document the analysis. It is a legal declaration only the account holder can make |

`docs/APP_STORE.md` holds the name, subtitle, description, keywords, review notes, age-rating
answers, and an owner checklist.

## 9. Milestones and gates

Commit locally after each one. Do not start the next until its gate passes.

1. **Kit core.** Models, themes, key files, lexer, tracker, completion engine, practice shell.
   *Gate:* tests pass on Linux, including tracking through a real `HeadlessTerminal`.
2. **SSH transport.** *Gate:* on Linux, against a throwaway localhost `sshd` and the `none`-auth
   demo server: key login, `none` login with banner, rejected auth, changed host key blocked,
   resize seen by `stty size`, UTF-8 round trip, 1 MB of output intact, probes, 8 parallel
   sessions with no crossed output, clean close, and detection of a killed server.
3. **App.** Hosts, workspace, terminal host view, completion UI, themes, keys, settings,
   practice shell, onboarding, menu commands.
   *Gate here:* `swiftc -parse` on every file plus project-file lint. SwiftUI cannot be
   type-checked on Linux, so this code is **unverified until CI runs on macOS**. Say so.
4. **Icon, docs, CI.** `ci.yml`: Linux package tests; on `xcode-27`, build, package tests, and
   XCUITest on an iPad simulator against a localhost `sshd` on the runner, with screenshots
   uploaded. *Gate:* workflow lint passes and docs match the code.
5. **After the GitHub repo exists** (lead session): push, run CI, fix until green, review
   screenshots.

### Working in this container

- Linux, no Xcode. Swift 6.4.4: `/opt/swift64/usr/bin/swift`. Swift 6.3.3 is at
  `/opt/swift/usr/bin/swift` as a fallback. `sshd`, `zsh`, `fish`, `tmux`, `git` and Go exist.
- Tailscale's `none`-auth demo server is built at
  `/tmp/claude-0/s/952914249145/scratchpad/ts/authnone` (`-addr 127.0.0.1:PORT`). Its source
  and pinned module versions sit next to it. Fetch it from source in CI; do not vendor it.
- Outbound HTTPS works only for allowed hosts such as GitHub. Never disable TLS checks.
- Keep each command short; run long builds in the background.

## 10. Test safety: hard rules

- Only these commands may be sent to a real shell in tests: `echo printf pwd ls cd cat seq
  stty true false exit uname sleep`, plus the three read-only probes and `git` inside a
  temporary fixture repository.
- Destructive strings may appear only as *text input to the pure classifier tests*. They must
  never reach a shell, an SSH channel or a process, including the practice shell in UI tests.
- Test `sshd` binds `127.0.0.1` on a high port, uses throwaway keys in a temporary directory,
  and is stopped by its own PID file. No changes to system SSH config or `~/.ssh`.
- Writes stay inside the repository and the scratch directory.

## 11. Definition of done

Every item in section 1 works on an iPad simulator in CI, tests are green on Linux and
macOS, and the hand-back lists honestly what was verified, what was not, and what only the
account holder can do (Apple Developer membership, signing, name reservation, export
declaration, submission).
