# Architecture

```
Packages/TotominalKit/Sources/TotominalKit   pure Swift: models, storage, completion, tracking,
                                             themes, key files, practice shell, session, workspace
Packages/TotominalKit/Sources/TotominalSSH   SwiftNIO SSH transport
App/                                         SwiftUI views and the UIKit terminal host
TotominalUITests/                            simulator tests
```

## One session

`SessionController` owns one pane's connection. It sits between a `TerminalTransport` (SSH or
the practice shell) and a `TerminalSurface` (the terminal view, or a bare emulator in tests).

- Output is fed to the emulator, then the `LineTracker` reads the command line from the screen.
- Input is shown to the tracker first, then written to the transport.
- The `CompletionEngine` is pure: it takes the line and the known facts and returns
  suggestions, plus the read-only probes that would add more.

The tracker reads the screen rather than keystrokes, so history recall and the shell's own
completion stay correct. It reports nothing until what was typed is echoed, which keeps
passwords out of suggestions and history. It only follows lines at recognised shell prompts.

The `AssistantFilter` treats what a model answers as untrusted: one plain line each, nothing
secret or disguised, and destructive commands can only be copied. `SessionController.insert`
types only at an empty prompt and never sends Return. Siri requests go through `IntentRouter`
to the front window and use the same path.

The on-device model is small and copies what it is shown, so `AssistantExamples` picks the few
requests in `examples.json` that are closest to the question, with commands known to be right.
It is asked for one command, since a second answer was wrong as often as right. The filter then
puts small slips right, drops commands that can't work, programs it has never heard of and
destructive commands nobody asked for, and the model gets one more try if nothing is left.
Commands in `examples.json` use single quotes: a double quote ends the model's answer early.

## Redrawing

`@Observable` tells SwiftUI that a value is about to change, before it has. SwiftUI sometimes
redraws at that very moment, reads the old value, and never draws the new one: a tapped computer
opened while the screen stayed on "No open sessions". `LateNotice` tells it after the change
instead, so every `@Observable` class declares

```swift
private let _$observationRegistrar = LateNotice()
```

`scripts/lint-project.py` fails when one doesn't.

A view's `onChange` can still miss the last of several changes in one frame. What must not be
missed doesn't go through a view: `SessionController.onScreenChange` tells the terminal directly.

## Where the terminal looks

SwiftTerm keeps a view that was scrolled back where it is, whatever happens below. The app moves
it to the newest line in three cases: the user sends something (`SessionController.onUserInput`,
which the emulator's own answers don't trigger), the program erased the history the view was
showing (`leaveErasedHistory`), and the view was at the newest line before its size changed
(`keepingScrollPosition`).

SwiftTerm also cuts the line being typed when the terminal gets narrower, and leaves it to the
program to draw it again. Turning, folding and opening the sidebar pass through widths that last
an instant and that no program hears of, so `TerminalHost` waits 200 ms before it accepts a
narrower one.

## Room

`isRoomy` in the environment says whether the window has room for the sidebar, splits and tabs in
the bar. It is true on an iPad unless the window is narrow, and on an open iPhone Duo. Use it
instead of asking whether the device is a phone. On an iPhone Duo the bar's tools often stand
beside the terminal, which `WorkspaceView.Space` recognises.

On the Duo's inner screen a sheet's page doesn't scroll from its top while the keyboard is up.
Apple's Contacts behaves the same. So Return goes to the next field in every form.

## Comfort

`ComfortSchedule` works out sunset from the time zone's city and the date, with no location.
`AppTheme.warmed(by:)` drifts a theme's tint in OKLab and keeps its text readable.
`AppModel.theme` is the one place that applies it.

## SSH

One connection per pane: Network.framework on Apple platforms, NIOPosix on Linux. Probes use a
second exec channel and are a closed list (`ReadOnlyProbe`); there is no way to run another
command beside the shell. Unknown host keys are asked about, changed ones block, and if the
saved keys can't be read the connection is refused.

## Tools on the computer

`ReadOnlyProbe.commandNames` lists the usual install folders and then the `PATH`, because a
command run beside the shell doesn't get the shell's own `PATH`. `RemoteContext.has` answers
yes, no or unknown, and nothing is hidden while it is unknown. `SessionController` lists again
after a command that installs something. The assistant's model is told only about the tools in
`Catalogue.tellingTools`, never the whole list.

## Pages

`App/Support/Rows.swift` holds the parts every page is made of: `RowLabel`, `WebLinkRow`,
`ActionRow`, `ToggleRow`, `NumberedSteps`, `CopyableCommand`, `KeyCaps`, `GroupTitle` and
`GroupNote`. `ThemedPage` colours all text alike, so what can be tapped must ask for the accent
colour itself; these parts do. Every way to add a computer opens the same guide.

## Code from others

| Part | Made by | Why not our own |
| --- | --- | --- |
| SwiftNIO with its SSH and Transport Services parts, Swift Crypto, Collections, Atomics, System and ASN.1 | Apple | Security code that Apple maintains |
| SwiftTerm | Miguel de Icaza and contributors | Apple offers no terminal emulator. This one has years of fixes, thousands of tests and fuzzing; ours would start with none |

SwiftTerm depends largely on one person, so its version is pinned and it is used in few places.
What a server may ask of it is limited in `TerminalDefaults`: no local files, no reading the
clipboard, and writing to it only with the user's permission. `StorageTests` checks this.

1.99.6 is a preview of 2.0. Move to 2.0 when it is released, because only the latest release
gets security fixes. After any update, look for new options that let a server reach the device,
run every package test and look at the pages in the practice shell.

## Data

JSON files in Application Support; keys and saved passwords in the Keychain, this device only.
A file that exists but can't be read is never written over.
