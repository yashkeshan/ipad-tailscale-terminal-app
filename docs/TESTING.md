# What is tested

Package tests (`Packages/TotominalKit/Tests`) run on Linux and on the iPad simulator. The SSH
integration tests start `sshd` and run on Linux only. UI tests (`TotominalUITests`) run on a
13-inch iPad, an iPhone and an iPhone Duo simulator, with a shorter pass on an iPad mini when
one is there.

| Feature | Package tests | Simulator UI tests |
| --- | --- | --- |
| Key sign-in | `SSHTests` (OpenSSH) | `SSHTests/testKeySignInParallelSessionsAndRemoteCompletion` |
| Password sign-in | `PasswordTests` | `SSHTests/testPasswordSignIn` |
| Tailscale SSH sign-in, banners, links | `NoneAuthTests`, `BannerLinks` | `SSHTests/testTailscaleStyleSignInShowsTheBannerLink` |
| Unknown and changed host keys | `OpenSSHTests`, `KeyTests` | `SSHTests/testChangedHostKeyIsBlockedUntilReplaced` |
| Connection errors | `OpenSSHTests` | `SSHTests/testRefusedConnectionExplainsItself` |
| Resize, UTF-8, large output, clean close, lost server, 8 sessions | `OpenSSHTests` | resize in the key sign-in test |
| Terminal emulation, full screen programs | `PracticeShellTests` | `PracticeShellTests` |
| Themes on the terminal, Settings and sidebar | `themesAreCompleteAndReadable`, button contrast | `testTerminalBackgroundMatchesTheDarkTheme`/`LightTheme`, `AppearanceTests` |
| Following the system appearance | | `testFollowsTheSystemAppearance` (iPad only: an iPhone simulator applies the setting too late) |
| Practice output fits narrow screens | `outputFitsTheWidth` | |
| Find and scrollback | | `TerminalTests` |
| Clearing, and typing while scrolled back, show the prompt | `reportsInputFromTheUserOnly` | `testClearShowsThePromptAgain`, `testClearShortcutLeavesTheHistory`, `testResetAndControlLShowThePromptAgain`, `testKeyRowReturnsToThePrompt` |
| The view stays on its line through turning, text size, splits, tabs and pages | | `testTheViewKeepsItsPlace` |
| The line being typed survives a new width | `keepsTheLineWhenTheWidthChanges` | `DuoTests` |
| iPhone Duo: folding, turning, splits and windows | | `DuoTests` |
| Return goes to the next field of a form | | `testReturnGoesToTheNextField`, `testReturnGoesThroughTheComputerForm` |
| Paste confirmation | `pasteConfirmation` | `TerminalTests/testRiskyPasteAsksFirst` (iPad) |
| Keyboard shortcuts, shortcuts panel, list while Command is held | `ShortcutTests` | `KeyboardTests` (iPad), kitty protocol in the key sign-in test |
| No keyboard for a terminal under a page | | `testAMenuInSettingsLeavesTheTerminalsKeyboardAway` |
| Extra key row | `keyRowBytes` | `TerminalTests/testKeyRowSendsControlAndArrows` |
| Tabs, restore, reconnect | `WorkspaceTests`, `SessionTests` | `WorkspaceTests` |
| Split panes and windows | `PaneTests`, `layoutTilesTheAreaWithoutOverlap` | `WorkspaceTests` (iPad only) |
| Closing questions, reopening tabs | `PaneTests`, `PromptTests` | `testClosingABusySessionAsksAndCanBeReopened` |
| Completion: ghost, bar, history, next command, typing slips, paths, branches | `CompletionEngineTests`, `SuggestionTests`, `TrackerTests`, `SessionTests` | `CompletionTests` |
| Command assistant and pinned commands | `AssistantFilterTests`, `AssistantExamplesTests`, `PinnedStoreTests` | `AssistantTests` (with a stand-in for the model) |
| Tools installed on the computer | `InstalledToolsTests` | `PageTourTests/testStartWithComputersAndAssistant` |
| Guided setup and the ways to it | `SetupTemplateTests` | `OnboardingTests` |
| Every page of Settings, Help, keys and setup can be reached | | `PageTourTests`, with a picture of each |
| Evening colours and sun times | `ComfortTests` | |
| Safety: secrets, destructive lines, passwords, hostile names | `SafetyTests`, `TrackerTests` | `testHistoryIsSuggestedAndPasswordsAreNot` |
| Key generation and import | `KeyTests` | `SSHTests/testImportExplainsAnUnusableKey` and key sign-in |
| Stored data that can't be read, fresh install | `StorageTests` | |
| A server can't read local files or the clipboard | `StorageTests` | |
| Remembering hosts, settings, tabs, passwords; older and damaged files | `CompatibilityTests` | `PersistenceTests`, `SSHTests/testSavedPasswordAndTrustSurviveRelaunch` |
| Onboarding, privacy, acknowledgements, about, large text | | `AppearanceTests` |
| App Review walk-through | | `ReviewWalkthroughTests` |
| Home Screen icon | | `HomeScreenTests` |

UI tests force light or dark from inside the app (`-ui-test-light`, `-ui-test-dark`), because
changing the simulator's appearance from a test did not take effect on every device.

Two settings change a whole run. They are given to `xcodebuild` as environment variables:

- `TEST_RUNNER_TOTOMINAL_REPLY_PAUSE=0.3` makes the practice shell answer 0.3 seconds later, as
  over a network. Some faults only show then.
- `TEST_RUNNER_TOTOMINAL_DUO_OPEN=1` unfolds an iPhone Duo for every test. There, use elements for
  gestures: XCUITest gives the open window the wrong shape, so shares of it land elsewhere.

## Not covered by any test

These need real hardware or a real network, so treat them as untested until someone works
through [the iPad checklist](IPAD_TESTING.md), which covers most of them:

- Secure Enclave keys (the simulator has no enclave to prove it)
- A real tailnet, Tailscale check mode in a browser, and network changes between Wi-Fi and mobile
- Holding Command on a real keyboard. `testHoldingCommand` uses a synthesized press with the
  wait cut to 0.2 s, and the list's picture is taken with it held open by a launch argument
- ⌘⌫ on a real keyboard, if `testDeleteToStartOfLineKey` skips: XCUITest may not send ⌫
- Hardware keys on an iPhone Duo. Its simulator passes none to any app, so those tests skip there
- The system clipboard: under UI tests the app keeps copied text in memory instead
- A physical keyboard, trackpad or mouse, and input methods for other languages
- Suspension in the background, the grace period and tmux resume on a real device
- What Apple Intelligence answers: tests use a fixed stand-in for the model
- Siri, Spotlight and Shortcuts, which the simulator tests don't call
- The evening colours on a real screen, with True Tone and Night Shift
- Keychain behaviour before the first unlock, and after deleting and reinstalling the app
- Resizing windows freely with Stage Manager, VoiceOver and Full Keyboard Access
