# Redesign: suggestions, splits, closing, first run, Siri

Plan for version 1.1. `docs/PLAN.md` still applies, above all its safety rules (section 10) and
"Safety rules" for completion. Where the two differ, this file wins.

## 0. Design from the user's side

Mockups: `docs/design/`. They show the intent; system controls keep their system look.

**Who and when.** Four moments decide whether the app feels good:

| Moment | What the person wants | So the app |
| --- | --- | --- |
| Checking on a job from the sofa, by touch | Is it still running? One tap back in | Lists open sessions first, each with folder and state |
| Hours of work with a keyboard | Nothing in the way, nothing that jumps | One row of controls; text never shifts; every action has a key |
| The first ten minutes | To reach my computer without knowing SSH words | Asks what they have, not for a port |
| Something went wrong | What happened, what to do now | Says it in the pane, with one main button |

**Principles**

1. *The terminal is the hero.* In a regular width there is one row of controls: tabs and tools
   share it. The window title that repeated the tab's name goes.
2. *Always know which computer you are on.* Typing into the wrong machine is the costliest
   mistake here. Each computer has a badge: its first letter on a colour, the same in sidebar,
   tab and pane header. The colour comes from the host id and the theme, and the letter means
   colour is never the only sign.
3. *Quiet when fine, clear when not.* No green dots. "Running", "Reconnecting" or a red mark
   with words appears only when it matters.
4. *One main action per screen*, filled in the accent colour. Everything else is plain.
5. *Nothing moves by itself.* The suggestion bar keeps its place and height. When it has
   nothing to say it shows the folder, dimmed. Slots don't reorder while a finger is down.
6. *Plain words.* "Computer", not "host"; "Use", not "Insert". SSH words appear once, with help.
7. *Mistakes are cheap.* Closing can be undone, commands wait for Return, setup can go back.
8. *One amber.* The cursor, the focused pane's line and the main button share the accent, so
   the eye finds "where I am" at once. It is used for nothing else.

**Identity.** The purple came from an earlier name and resembles another app. Totominal Dusk
and Dawn take the icon's colours: navy and cream, amber accent, coral and green. The old
palette stays as "Totominal Violet".

Exact colours, all 16 per theme: `docs/design/palettes.json`. Section 8 explains them.

**Empty and error states** are designed, not left over: no computers yet (one button: Add a
computer), no open sessions (your computers, most recent first), sign-in failed, not reachable
("Is your VPN connected?" and Try Again), session ended.

## 1. What the review found

App Store listings and iPad screenshots of 12 SSH apps were compared on 2026-12-23.

| App | Close to ours | Different |
| --- | --- | --- |
| rootshell | Dark purple look, sidebar, tab pills, bordered split panes | Session list, agents, screen sharing |
| La Terminal | Same emulator (SwiftTerm), tab strip, Apple Intelligence commands | Command search panel, monitoring |
| Termius | Autocomplete, split view, sidebar of hosts | Coloured host cards, snippets side panel, account |
| Herdr, Moshi | Sidebar beside a terminal, bordered panes | Built around coding agents |
| Prompt 3, Blink, ShellFish, WebSSH | Terminal and key bar only | Little shared layout |

A sidebar, tabs and panes are standard iPadOS parts, so sharing them is expected. What must be
ours is how they behave: a header for every pane, suggestions that know what comes next, a
guided first connection, and the warm spinning-top identity. Never copy another app's layout,
wording or artwork.

Problems in our own app:

1. `SessionController.send` clears every suggestion until the echo returns, so they flicker on
   each key, worst over a slow VPN.
2. The dimmed text is just the first match. One typed letter is enough to show a guess, so it
   is often wrong. A wrong guess costs more than no guess.
3. Ranking ignores the previous command and the folder.
4. Nothing is offered on an empty line, where a prediction helps most.
5. Up to 24 chips of mixed kinds in a scrolling row can't be read at a glance.
6. Panes have no name, no close button and no way to be enlarged, evened out or rearranged.
7. Closing a busy session gives no warning and can't be undone.
8. The first run is one page of text; a newcomer still has to fill in an empty form.

## 2. Suggestions

**Principle: say little, be right, never move.** Three layers, all through one ranker:

| Layer | When | Look |
| --- | --- | --- |
| Dimmed text | Confident only | At the cursor. → takes all, ⌥→ takes one word |
| Suggestion bar | Up to 3 | Three equal slots like the system keyboard's bar, or only as many as needed on a narrow screen: icon, text, short reason |
| Assistant | When asked (⌘J or the sparkles button) | Search history and commands, or describe the task |

### Ranking (`TotominalKit`, pure and tested)

- `HistoryEntry` gains `directories: [String: Int]` and `after: [String: Int]` (counts by
  previous command), each capped at 8, dropping the weakest. Old files load unchanged. The
  directory and previous command obey `isStorable`; anything not storable is left out.
- Score = recency and frequency (existing), times (1 + 2·share after the previous command),
  times (1 + share in this directory). Shares are 0 to 1. Constants live in one place.
- Exact prefix before fuzzy. A word from the catalogue never outranks a history line that
  matches and was used at least twice.
- **Typing `cd`, `cat`, … :** a history line whose path is known not to exist in the listing
  already fetched is dropped.
- **Dimmed text needs confidence.** Show it only if the line is a prefix match and either: a
  history line used twice or more, or used once in this directory; or the typed word has 2 or
  more characters and one catalogue word, path or branch is the only prefix match. A line of
  one character shows history only, used 3 times or more.
- **Next command on an empty line.** Offered only after a command was run in this session,
  from: `after` counts of 2 or more; then a small bundled table of everyday follow-ups
  (`Resources/followups.json`, e.g. `git add` → `git commit -m "`, `git commit` → `git push`,
  `git clone X` → `cd X`, `mkdir X` → `cd X`, `ollama pull X` → `ollama run X`,
  `python3 -m venv .venv` → `source .venv/bin/activate`). `X` is copied from the previous
  command only when it passes `ShellText.isSafeCandidate` and is escaped. The dimmed text shows
  a next command only from the user's own counts, 3 or more; otherwise bar only.
- **Typing slips.** When the first word is unknown, no prefix matches it, and exactly one
  known command is one edit or swap away (`gti`), offer the corrected line in the bar. Never
  as dimmed text, never for words under 3 characters.
- **Learning.** "Don't suggest this" in a slot's context menu removes that line from the
  host's history and blocks it (`HistoryStore.block(_:host:)`, stored, cleared with history).
- Destructive and secret-looking lines are never offered by any layer, as today.
- `Suggestion.detail` is the reason: "Often next", "Used here", "Used 12 times", or the
  catalogue description. `CompletionEngine.limit` becomes 3 for the bar.

### No flicker (`SessionController`)

When typed bytes are printable text equal to the start of the current dimmed text, trim it at
once by those characters, and keep the bar as it is until the echo arrives. Never *accept*
against an unconfirmed line: `accept` still needs the echoed line to match. If the echo doesn't
confirm the trimmed text, clear it. Unechoed input (passwords) must still show nothing after
the echo wait: if no output arrives within 400 ms, clear. Any other key clears as today.

`acceptGhostWord()` inserts up to and including the end of the next word (spaces, `/` and `-`
groups as in fish: stop after a space-delimited word, or after `/`). Never sends Return.

### Assistant

A sheet (iPad: `.presentationDetents([.medium, .large])`) with one text field and one list:

- **Matches** from pinned commands, this host's history and the catalogue, as you type.
- **Describe it**: "Ask Apple Intelligence" sends the words to the on-device
  `SystemLanguageModel` and shows the command that does it, with a one-line explanation.
- Tapping puts the command on the command line. It is **never run**; the user presses Return.
  If the line isn't empty, offer Copy only. If a program is running, offer Copy only.
- A destructive command is shown with a warning, can only be copied, and says why.
- Pin or unpin any command.

Rules for the model:

- On device only (`SystemLanguageModel.default`), never `PrivateCloudComputeLanguageModel`,
  so nothing typed leaves the device and the privacy label stays "Data Not Collected".
- Check `availability` and `supportsLocale()`. If unavailable, say why in one sentence
  (not supported, turned off in Settings, still downloading) and keep Matches working.
- Use `@Generable` structured output, low randomness, a short fixed instruction, and a new session per
  question. Send only the question, the system family if known, and the folder name and
  installed tools when the question mentions them. Never
  terminal output, passwords, host names or addresses.
- Treat the answer as untrusted: single line, `ShellText.isSafeCandidate`, length limit,
  `DestructiveClassifier`, `SecretDetector`. This filter is `AssistantFilter` in the package.
- Label results "Made by Apple Intelligence. Check before you run it."
- Handle every error with a sentence and a Retry button. Cancel when the sheet closes.
- AI is not used for as-you-type suggestions: it is too slow per key and may invent commands.

## 3. Panes

- With 2 or more panes, each has a **header** (32 pt drawn, 44 pt to touch): badge, name, folder, state when not fine, a menu,
  an enlarge button and a **close button**. One pane has no header; its tab does the job.
- **Divider:** one clear 1 pt line, full length, with a grab handle and a 34 pt touch area. It
  thickens while dragged, snaps near ⅓, ½ and ⅔, and a double tap evens it out. A pane never
  gets smaller than 160 × 120 pt: refuse a split that can't fit (`Workspace.canSplit(_:in:)`).
- **One Split button** in the toolbar, a menu: Split Right, Split Down, then "Open in split"
  (same computer, other hosts, practice shell), then Arrange: Side by Side, Stacked, Grid,
  One Large, Even Sizes.
- **Enlarge** (⇧⌘↩) shows one pane over the others and back; the others keep running.
- Pane menu: Split Right, Split Down, Swap with Next, Move to New Tab, Reconnect or
  Disconnect, Close Pane.
- Narrow windows and iPhone show one pane plus a "1 of 3" switcher in the tab strip.
- Focus: the focused pane has an accent line under its header and full strength; others keep
  readable text and only their header dims. No ring around the text.

Package API: `Workspace.arrange(_: PaneArrangement)`, `equalize(split: UUID?)`,
`swap(_:_:)`, `movePaneToNewTab(_:)`, `zoomedPane: UUID?` on `WorkspaceTab` (Codable,
optional), `PaneNode.snapped(ratio:)`. Sessions belong to pane ids, so moves keep them alive.

## 4. Closing

- A visible close button on every tab and every pane header, 44 pt, labelled for VoiceOver.
- `SessionController.isBusy`: connected and (alternate screen, or a line was submitted and no
  prompt has returned). If that can't be known, treat it as busy.
- Setting "Ask before closing": When busy (default), Always, Never.
- The question names what ends: "Close studio? A program is still running." For a tmux host:
  "Your work keeps going in tmux." Buttons: Close (destructive), Cancel. Closing several says
  how many. The same check covers ⌘W, ⌥⌘W, ⇧⌘W, the buttons and the menus.
- **Reopen Closed Tab** (⇧⌘T) brings back the last 10 layouts of this window with new
  connections. It says so nowhere it could suggest the old program is still running.
- When a session ends by itself, the pane stays with its text, the reason, and Reconnect and
  Close buttons.

## 5. First run

Short, optional, and possible to repeat from Help and from the sidebar ("Guided setup").

1. **Welcome**: icon, one sentence, "Set up a computer" and "Just look around".
2. **What are you connecting to?** Mac; Linux computer or AI workstation; Raspberry Pi or home
   server; cloud server. Each is a `SetupTemplate` (package, tested) with suggested user name,
   port, sign-in, tmux, theme, and the steps to turn on SSH there.
3. **How do you reach it?** Same network (`name.local`), Tailscale or another VPN (machine
   name or `100.x`), or a public address. Shows the right example and checks the entry.
4. **How do you sign in?** Password, a new key (creates it and shows the one-line install
   command), or Tailscale SSH.
5. **Connect**: saves the host and opens it. Errors use the existing sentences.

Templates only fill in the form; never add made-up hosts to the list. Skip is always visible.
"Just look around" opens the practice shell with TipKit tips, one at a time: take a
suggestion, split, close, ask the assistant. Tips are off in UI tests.

## 6. Clear lines and spacing

- System separators in lists. 1 pt separators (theme `separator` colour) between sidebar, tab
  strip, pane headers and terminal; none around text. A test checks that each theme's separator can be
  seen against its background (contrast 1.5:1 or more).
- Terminal text has an 8 pt inset. Spacing uses 4, 8, 12, 16 and 24 only.
- Sidebar: Open (badge, name, folder), Computers (badge, name, address), Practice.
- The toolbar keeps Split, Find, Assistant and More. Everything else goes in More.
- Keep every rule in PLAN section 6: no glass behind text, no glass on glass, Dynamic Type,
  Reduce Transparency, Increase Contrast, Reduce Motion, VoiceOver labels.

## 7. Siri, Spotlight and Shortcuts

App Intents, all in `App/Intents/`:

| Intent | Does | Runs a command? |
| --- | --- | --- |
| Connect to Computer | Opens the app and connects | No |
| Open Practice Shell | Opens it | No |
| Suggest a Command | Opens the assistant with the words filled in | No |
| Type Pinned Command | Opens the computer and types it at the prompt | No, the user presses Return |

- `HostEntity: IndexedEntity` exposes the display name only, never address or user name.
- `AppShortcutsProvider` gives phrases with the app name. Connecting by hand donates the
  intent through `IntentDonationManager`, so the system can suggest it.
- `supportedModes = .foreground(.immediate)`; connecting needs an unlocked device.
- Setting "Siri and Spotlight" (on). Turning it off, or deleting a host, removes its index
  entries and donations. No intent ever runs a command without the user.

## 8. Comfortable colours

**Our own themes.** Dawn (light default), Linen, Dusk (dark default), Moss and Ember; the old
purple stays as Totominal Violet. They are made in OKLCH by `docs/design/comfort-palettes.py`:

- No pure black or white. Text is 9:1 to 12:1 against the background: clear, but no glare.
- The six colours of a theme have the same lightness and moderate strength, so none shouts.
- Backgrounds carry a slight tint. Light themes suit bright rooms, dark ones dim rooms.

**The room.** iPads and iPhones with True Tone measure the light in the room and adapt the
screen. `UIWhitePointAdaptivityStyleReading` in `Info.plist` asks for the stronger version made
for reading. No app can read the room's colour temperature itself, so we never claim to.

**The time of day.** Light and dark follow the system, as Apple advises. On top of that,
"Warmer in the evening" drifts the active theme, of any name, towards warm:

- Amount: 0 by day. It rises smoothly from 30 minutes before sunset to 2 hours after, and
  falls from 30 minutes before sunrise to 1 hour after. The rise never starts before 17:00 or
  after 20:30; the fall ends between 07:00 and 09:00.
- Sunrise and sunset come from the time zone's own city (`zone1970.tab`, public domain) and the
  date. No location permission, nothing leaves the device. Unknown zones and polar days use
  18:30 and 07:00.
- The amount times the `warmth` setting gives `w`. `AppTheme.warmed(by: w)` works in OKLab,
  as in `warmed()` in the script: it keeps lightness, moves the tint of the background, text,
  selection and separators towards warm, and nudges the other colours. Contrast floors: text
  7:1, colours 4.5:1 unless the theme began lower, in which case never below where it began.
- Steps are too small to notice (at most 0.02 every few minutes). Never an animation, never a
  jump while typing. On return to the app it simply shows the right colours.
- With Increase Contrast on, `w` is 0.
- Setting: Evening (default), Always, Off, and a strength slider with a live preview and the
  sentence "Night Shift warms the whole screen as well. If it feels too warm, turn one of them
  down." Programs that pick their own exact colours aren't changed.
- Say "comfortable", never "healthy", "protects your eyes" or "helps you sleep".

## 9. Work split

Agents own files; nobody edits another's. Shared settings, shortcuts and window flags are
already in place on this branch.

| Part | Owns |
| --- | --- |
| A Suggestions | `CompletionEngine`, `History`, `SessionController`, `followups.json`, `BottomBar`, `PaneSession`, `PaneTerminalView`, `CompletionTests` (both) |
| B Panes and closing | `Workspace`, `PaneArea`, `PaneView`, `TabStrip`, `WorkspaceView`, `WindowState`, `ConnectionOverlay`, `Themes` separator, `WorkspaceTests` |
| C First run, assistant, Siri | `SetupTemplate`, `AssistantFilter`, `PinnedStore`, `App/Onboarding`, `App/Assistant`, `App/Intents`, `RootView`, `HostListView`, `HostEditorView`, `InfoViews`, `SettingsView`, `AppModel`, new UI tests |
| D Comfort | `Comfort.swift`, `suntimes.json` and its script, `App/Comfort`, `ComfortTests` |

## 10. Done when

Package tests pass on Linux; the app builds without warnings; every UI test passes on iPad and
iPhone simulators; screenshots are checked by eye in light and dark at two text sizes; store
text, screenshots, help, support page and iPad checklist match the new design.

## 11. Every page, second pass

What was wrong: Settings was one long form, and two different buttons led to adding a computer.
Links and buttons looked like body text, instructions were paragraphs, and the legal pages were
walls of words.

- **One way in.** "Add a computer" is the same guide everywhere: start page, sidebar, Settings,
  Help, the More menu and ⇧⌘N. Its first page also offers "Enter details myself".
- **Turning on SSH is a step of its own,** numbered, with commands that can be copied.
- **Settings is a short list of topics.** Each has an icon and shows its current value, and each
  opens a page about one thing. Notes say what a setting does, not how it works.
- **What can be tapped looks like it.** Accent colour for actions, an arrow for web links with
  the site's name under them, a chevron for pages, red only for deleting.
- **Help is a list of topics,** each a page with steps, key caps and commands to copy.
- **Privacy and Terms** begin with what matters in a card, then short sections. The words are
  the same as on the website.
- **Acknowledgements** list each project, with its licence on a page of its own.
- **Icons** are plain symbols on tiles in the theme's own colours, so they suit all 31 themes.
  The contrast of symbol and tile is tested.
- **Done is on every page of a sheet,** so nobody has to go back first.
