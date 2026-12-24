# App Store submission

Text to paste into App Store Connect, and the steps only the account holder can do.
Check every claim here against the build you upload.

## Listing

| Field | Value |
| --- | --- |
| Name | Totominal |
| Subtitle | SSH terminal with suggestions |
| Bundle ID | `io.github.yashkeshan.totominal` |
| SKU | `totominal-ios` |
| Primary category | Developer Tools |
| Secondary category | Utilities |
| Price | Free, no in-app purchases |
| Support URL | https://www.yashkeshan.com/products/totominal/support |
| Marketing URL | https://www.yashkeshan.com/products/totominal |
| Privacy policy URL | https://www.yashkeshan.com/products/totominal/privacy |
| Licence agreement | Apple's standard one (leave as is). The app's own terms, at https://www.yashkeshan.com/products/totominal/terms, add to it |

### Keywords

```
shell,tmux,remote,server,linux,console,command line,autocomplete,devops,homelab,split,tabs,cli
```

### Promotional text

```
Work with the computers you own from your iPad or iPhone. Totominal suggests commands, files and branches as you type, and you can try it offline.
```

### Description

```
Totominal is an SSH terminal for iPad and iPhone that helps you type less.

As you work, it suggests the rest of your command: from what you ran before and where, from a built-in list of common tools, and from the files, commands and Git branches on the computer you are connected to. It learns your usual next step, catches typing slips, and stays quiet when it isn't sure. Take a suggestion with one key or one tap. Totominal never presses Return for you.

ASK IN YOUR OWN WORDS
• Describe what you want to do, and Apple Intelligence suggests commands on your device, where it is available
• Search and pin the commands you use most
• Ask Siri to connect to a computer, or build a shortcut

WORK IN PARALLEL
• Tabs, split panes and several windows, each with its own live session
• Arrange panes side by side, stacked or in a grid, and enlarge one when you need the room
• Asks before it closes anything that is still running, and reopens closed tabs
• Remembers your computers, settings and open tabs
• A full set of Mac-style keyboard shortcuts, all listed with ⌘/
• Optional tmux resume, so work keeps running when your iPad sleeps

MADE FOR A REAL TERMINAL
• True colour, mouse support, international text and emoji
• Find in scrollback, tappable links, adjustable text size
• Extra key row for when you have no keyboard attached

COMFORTABLE COLOURS
• 31 themes, five of them made for long sessions
• Colours grow gently warmer in the evening, without using your location
• Catppuccin, Dracula, Nord, Gruvbox, Tokyo Night, Rosé Pine, Solarized and more
• A theme colours the whole app, and can follow light and dark mode
• Give each computer its own theme, so you always know where you are

YOUR NETWORK, YOUR KEYS
• Connect over your home network or the VPN you already use
• Sign in with a password, a key made on your device, or Tailscale SSH
• New computers ask before you trust them, and a changed server key is blocked
• Private keys are kept in the Keychain on your device

EASY TO START
Guided setup for a Mac, an AI workstation, a home server or a cloud server, with the steps to turn on SSH. The built-in practice shell is simulated and works offline, so you can explore every feature first.

PRIVATE AND OPEN SOURCE
No accounts, ads, analytics or tracking. The source code is public.

You need a computer that runs an SSH server. RSA keys, passphrase-protected key files and one-time-code sign-in are not supported. Totominal is not made by or affiliated with Tailscale.
```

### Review notes

```
Totominal is an SSH terminal. It connects only to computers the user owns and adds. It needs no account.

HOW TO REVIEW WITHOUT A SERVER
1. Open the app and tap "Just look around". It is simulated on the device, works offline and executes nothing.
2. Type "git " and tap a suggestion in the bar. Type "git stat" and grey text appears at the cursor: press Right Arrow on a keyboard to take it. Accepting never presses Return.
3. Type "help" for the simulated commands. Try "colors", "unicode", "top" (press q to leave) and "password-demo" (suggestions stop at password prompts).
4. Open a second tab, then choose Split > Split Right at the top. Each pane is a separate session with its own close button.
5. In Settings, open Appearance and choose another theme. The whole app changes colour.
6. With a keyboard, press ⌘/ for all shortcuts.
7. Tap the sparkles button and describe a task. On a device with Apple Intelligence it suggests commands. Without it, the same screen searches common commands.

ABOUT THE APP
- It does not provide or configure a VPN and uses no Network Extension. Users may reach their computers over a VPN they already have.
- "Tailscale SSH" in the host form is the SSH "none" sign-in method that Tailscale's SSH server uses. The app contains no Tailscale code and is not affiliated with Tailscale.
- It downloads and runs no code on the device. Commands run on the user's own computer.
- The local network permission is used only to reach computers the user adds.
- To suggest file names, installed commands and Git branches, the app runs three fixed, read-only listing commands on the connected computer.
- The command assistant uses Apple's Foundation Models framework on the device only. Its answers are labelled, are only typed at the prompt when the user taps Use, and are never run by the app. Risky commands can only be copied.
- Siri and Shortcuts can open a connection or type a command the user has pinned. They never run one.
- It has no background modes. The system suspends connections in the background.
- It collects no data.
```

## Questions App Store Connect asks

| Question | Answer |
| --- | --- |
| App privacy | "No, we do not collect data from this app" |
| Age rating | Answer "None" or "No" to every content question. The app has no built-in browser, chat between users, or user content |
| Third-party content | The colour themes and libraries are open source. See Acknowledgements in the app |
| Generative AI | Apple's on-device model only, to suggest shell commands. No other AI service |
| Encryption | The app uses encryption. **You must answer this yourself.** See below |
| EU trader status | **You must decide this yourself.** Apple asks every developer |

**Encryption.** The app uses standard algorithms for SSH. The protocol comes from Apple's
open-source SwiftNIO SSH. On iOS the cryptography comes from Apple's CryptoKit, through Swift
Crypto. The app has no proprietary encryption. `ITSAppUsesNonExemptEncryption` is left unset
on purpose, so App Store Connect asks you for each build. The answer is a legal declaration by
the account holder. Read Apple's
[export compliance overview](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance),
which also covers France, and get advice if you are unsure.

## Screenshots

Apple accepts 1 to 10 per device size, with no transparency.

| Device | Size in pixels |
| --- | --- |
| iPad 13-inch (required) | 2064 × 2752 or 2752 × 2064 |
| iPhone, medium display (required) | 1206 × 2622 |
| iPhone Duo, outer display (optional) | 1398 × 2034 |
| iPhone Duo, inner display (optional) | 2853 × 2007 |

Apple will require the iPhone Duo pictures from April 2027 for apps built with the iOS 27.1 SDK or
later.

Use only practice-shell content or made-up hosts. There are eight pictures for each device, in
this order, in `build/promo/store/` under `ipad`, `iphone`, `duo-outer` and `duo-inner`:

| File | Words on the picture |
| --- | --- |
| `1-suggestions.png` | It finishes your commands |
| `2-panes.png` | Work side by side (iPhone and folded Duo: Many computers, in tabs) |
| `3-assistant.png` | Ask in your own words |
| `4-add-a-computer.png` | Add a computer, step by step |
| `5-computers.png` | All your computers in one place |
| `6-themes.png` | 31 themes, light and dark |
| `7-evening.png` | Warmer colours in the evening |
| `8-keys.png` | Keys made on your iPad (or iPhone) |

`StoreScreenshotTests` takes the screens in a simulator and `scripts/edit-promo.py` adds the
words and the device. The answers in the third picture come from Apple Intelligence, so read
them before you use a new one.

## App previews

Up to three videos per device size, 15 to 30 seconds, showing only the app.

| Device | Size in pixels | File |
| --- | --- | --- |
| iPad 13-inch | 1600 × 1200 | `build/promo/out/app-store-ipad.mp4` |
| iPhone 6.9-inch | 886 × 1920 | `build/promo/out/app-store-iphone.mp4` |

`scripts/record-promo.sh` films the app in a simulator and `scripts/edit-promo.py` cuts the
films. The pictures and videos are not kept in this repository.

## Owner checklist

1. Done: paid Apple Developer Program membership.
2. Accept the latest agreement in App Store Connect, if it asks.
3. Done: the bundle ID is registered and the app record exists.
4. Check trademarks before you submit: search "Totominal", "Toto" and
   "Tototerminal" in classes 9 and 42, in every country that matters to you.
5. Publish the website's Totominal pages before you submit. App Store Connect and the app link to
   its support, privacy and terms pages, and the support form there is how people reach you.
6. Fill in the copyright line with your legal name, and your contact details for App Review.
7. In Xcode, choose your team under Signing & Capabilities.
8. Choose Any iOS Device, then Product > Archive, then Distribute App.
9. Install the build through TestFlight and test it on a real iPad, on your own network. The
   simulator can't check the Secure Enclave, a real VPN or a physical keyboard.
10. Paste the text above, add the screenshots, answer the questions, and submit.
