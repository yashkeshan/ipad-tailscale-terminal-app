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

## Comfort

`ComfortSchedule` works out sunset from the time zone's city and the date, with no location.
`AppTheme.warmed(by:)` drifts a theme's tint in OKLab and keeps its text readable.
`AppModel.theme` is the one place that applies it.

## SSH

One connection per pane: Network.framework on Apple platforms, NIOPosix on Linux. Probes use a
second exec channel and are a closed list (`ReadOnlyProbe`); there is no way to run another
command beside the shell. Unknown host keys are asked about, changed ones block, and if the
saved keys can't be read the connection is refused.

## Data

JSON files in Application Support; keys and saved passwords in the Keychain, this device only.
A file that exists but can't be read is never written over.
