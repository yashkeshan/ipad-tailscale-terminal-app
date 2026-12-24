# Testing Totominal on a real iPad

This covers what the simulator can't prove. Allow about an hour. Parts 1 to 3 and most of
part 5 work offline; part 4 needs a computer you can reach over SSH.

Mark each test **Pass**, **Fail** or **Skip**. For a failure, write down what you saw instead
and take a screenshot. Every command here is harmless: `echo`, `stty size`, `sleep` and `exit`.
Don't put addresses, user names or passwords in this file, because the repository is public.

| Fill in | |
| --- | --- |
| Date | |
| iPad model and iPadOS version | |
| Keyboard model | |
| Version and build, shown in TestFlight | |

## Before you start

You need the iPad with iPadOS 26 or later and a keyboard with a ⌘ key.

**With TestFlight (easiest)**

1. In App Store Connect, open **Totominal > TestFlight** and wait until the build has finished
   processing. Answer the encryption question if it asks.
2. Under **Internal Testing**, create a group, add yourself and add the build.
3. Install Apple's **TestFlight** app on the iPad, sign in, and install Totominal from it.

**With Xcode**, if there is no TestFlight build: connect the iPad to the Mac with a cable, open
`Totominal.xcodeproj`, choose your team under **Signing & Capabilities** (don't commit that
change), choose your iPad and press **Run**. Then press **Stop** and open the app from the Home
Screen. Turn on **Settings > Privacy & Security > Developer Mode** on the iPad if Xcode asks.

Then connect the keyboard and check that it types in Notes.

## Part 1: The keys the simulator couldn't settle

Open **Practice Shell** and tap the terminal before each test.

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 1.1 | Type `wrong words`, don't press Return, then press ⌘⌫ | The typed words disappear; the prompt stays | |
| 1.2 | Type `echo kept` and press Return | `kept`, with nothing in front of it | |
| 1.3 | Press ⌘T, then type `echo second` and press Return | A second tab opens and shows `second` | |
| 1.4 | Press ⌃Tab once | The first tab shows. It moves one tab, not two | |
| 1.5 | Press ⌃Tab again | The second tab shows | |
| 1.6 | Press ⌘T for a third tab, then ⌃⇧Tab once | The second tab shows | |
| 1.7 | Press Tab on its own | You stay on the same tab | |
| 1.8 | Type `echo needle`, press Return, then ⌘F. Type `needle` | The find bar opens and counts 2 matches | |
| 1.9 | Press ⌘G twice, then ⇧⌘G | The highlighted match changes each time | |
| 1.10 | Tap **Done** in the find bar and type `echo back` | The terminal takes your typing again | |

## Part 2: Other keyboard shortcuts

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 2.1 | Hold ⌘ on its own for about 2 seconds | The list of commands appears | |
| 2.2 | Let go of ⌘ | The list disappears | |
| 2.3 | Press ⌘C or another shortcut quickly | The list doesn't flash up | |
| 2.4 | Press ⌘/ | The Keyboard Shortcuts panel opens. Tap **Done** | |
| 2.5 | Press ⌥⌘, | Settings opens. Tap **Done** | |
| 2.6 | Press ⌘D, then ⇧⌘D | The pane splits right, then down | |
| 2.7 | Press ⌥⌘← and ⌥⌘→ | The highlighted pane changes | |
| 2.8 | Press ⌘W twice | One pane closes each time | |
| 2.8a | Press ⇧⌘T after closing a tab with ⌥⌘W | The tab comes back with a new session | |
| 2.8b | Split a pane, then press ⇧⌘↩ twice | One pane fills the window, then both are back | |
| 2.9 | Press ⌘+ three times, then ⌘0 | The text grows, then returns to normal | |
| 2.10 | Type `half` and press ⌃C, then `half` and ⌘. | Both show `^C` and a new prompt | |
| 2.11 | Copy one line of text in Notes, then press ⌘V in Totominal | The text is pasted | |
| 2.12 | Copy two lines in Notes, then press ⌘V in Totominal | Totominal asks before pasting. Choose **Cancel** | |
| 2.13 | Press ⌘N | A second Totominal window opens | |

## Part 3: Remembering settings

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 3.1 | In Settings > Appearance, turn off **Match system appearance**, choose the **Dracula** theme and make the text bigger | The whole app changes colour | |
| 3.2 | Open two tabs. Swipe Totominal away in the app switcher, then open it again | The theme, text size and both tabs are back | |
| 3.3 | Turn the iPad to portrait and back | The text fits again and nothing is cut off | |

## Part 4: Real connections

Use a computer you own. On a Mac, turn on **System Settings > General > Sharing > Remote Login**
first, and remember whether it was off before. Away from home, connect Tailscale or your VPN on
the iPad before you start.

To see the computer's real fingerprints, run this **on the computer itself**:

```sh
for f in /etc/ssh/ssh_host_*_key.pub; do ssh-keygen -lf "$f"; done
```

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 4.1 | Tap **Add a computer**, then **Enter details myself**. Enter the address, port 22 and your user name, choose **Password**, and tap **Save**. Then tap the computer | It asks for the password | |
| 4.2 | Enter a wrong password on purpose, and continue | The first-connection question shows a fingerprint | |
| 4.3 | Compare it with the list from the computer. Only if it matches, tap **Trust and Connect** | The sign-in is rejected, with a clear message | |
| 4.4 | Tap **Reconnect** and enter the right password. Turn on **Save password on this device** | You get the computer's prompt, with no fingerprint question | |
| 4.5 | Type `echo hello-$((40+2))` | `hello-42` | |
| 4.6 | Type `stty size`, turn the iPad, and type it again | The two sizes differ | |
| 4.7 | Press ⌘T and open the same computer again. Type `sleep 20; echo done` there, then go back to the first tab and type `echo free` | `free` appears at once; `done` appears later in the other tab | |
| 4.8 | Type `cd ` and wait | Folder names from the computer are suggested | |
| 4.9 | Swipe Totominal away and open it again. Tap **Connect** or **Reconnect** in the tab | It connects without asking for the password or the fingerprint | |
| 4.10 | Switch to another app for 10 seconds and come back | The session still works | |
| 4.11 | Type `seq 300`, swipe down to scroll back, then type `clear` and press Return | The screen is empty except for the prompt at the top. Nothing has to be scrolled | |
| 4.12 | Type `seq 300`, scroll back, then press an arrow key or tap a suggestion | The view returns to the prompt | |
| 4.13 | Type a long line without pressing Return, then turn the iPad and turn it back | The whole line is still there. Press ⌃C | |
| 4.14 | Type `exit` | It says the shell ended and offers **Reconnect** | |

### Signing in with a key

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 4.15 | Edit the computer, choose **Key**, tap **Manage Keys**, name a key and tap **Generate Ed25519 Key** | The key is listed | |
| 4.16 | Open the key and tap **Copy Command**. Run that command once in a session on the computer | It finishes with no error | |
| 4.17 | Choose the key for the computer, save, and connect | It signs in with no password | |
| 4.18 | Repeat 4.15 to 4.17 with **Generate in Secure Enclave (P-256)** | It signs in with no password | |

### Over Tailscale (optional)

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 4.19 | Turn off Wi-Fi so the iPad uses mobile data or another network. Connect Tailscale, then connect to the computer's `100.x` address | You get the computer's prompt | |
| 4.20 | If the computer uses Tailscale SSH, add it with **Tailscale SSH** chosen | It signs in, or shows a link to approve in the browser | |

## Part 5: The new design

Use the practice shell unless a test says otherwise. Every command here only prints or lists.

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 5.1 | Install the app fresh, or tap **Add a computer** in the sidebar | Short steps, the second with numbered instructions for turning on SSH, and **Skip** or **Cancel** always there | |
| 5.2 | Type `git stat` slowly | `us` appears in grey. Nothing flickers while you type | |
| 5.3 | Press → and then ⌃C | The line becomes `git status` and is not run | |
| 5.4 | Type `gti status` | The bar offers `git status` | |
| 5.5 | Touch and hold a suggestion with a clock icon, choose **Don't suggest this** and type the same letters again | It is no longer offered | |
| 5.6 | Use **Split** at the top, then drag the line between the panes and double tap it | The panes resize smoothly, then become even | |
| 5.7 | Choose **Split > Arrange > Stacked**, then tap the close button of one pane | The panes stack; one closes and the keyboard still works in the other | |
| 5.8 | Run `top`, then tap the tab's close button | It asks first. **Cancel** keeps it open. Press q | |
| 5.9 | Press ⌘J and type `list files by size`. If **Ask Apple Intelligence** is there, tap it | The on-screen keyboard goes away and a command appears, labelled as made by Apple Intelligence | |
| 5.10 | Tap **Use** on one that only lists | It is typed at the prompt and not run. Press ⌃C | |
| 5.11 | With a named computer saved, say "Connect to *name* in Totominal" to Siri | Totominal opens and connects, or asks for the password | |
| 5.12 | In Settings > Appearance, set **Warmer colours** to **Always** and move the slider | The whole app grows warmer, and text stays easy to read. Set it back to **Evening** | |
| 5.13 | Use the app after sunset | The colours are a little warmer than by day | |
| 5.14 | Connect to a computer that has an AI tool such as Claude Code or Ollama. Type its first two letters | The tool is suggested. One that isn't installed there is not | |
| 5.15 | Take the suggestion for the tool and type a space, but don't press Return | What people usually type next is offered. Press ⌃C | |
| 5.16 | Open every page in Settings and Help, and tap one web link | Each page is easy to read, and the link opens in the browser | |
| 5.17 | Without a keyboard attached, open Settings > Appearance and change **Warmer colours** a few times | The on-screen keyboard never comes up behind the page | |
| 5.18 | On an iPhone Duo only: open a practice shell while it is folded, unfold it, use **Split**, then fold and unfold it again | The session goes on. The panes, the sidebar button and the tabs appear when it is open, and one pane shows when it is folded | |

## Tidy up

1. On the computer, remove the test keys: open `~/.ssh/authorized_keys` in a text editor and
   delete only the lines you added in 4.16 and 4.18.
2. Turn **Remote Login** off again if it was off before.
3. In Totominal, delete the test computers and keys you don't want to keep.

## Result

| | |
| --- | --- |
| Tests passed / failed / skipped | |
| Failures (test number and what you saw) | |
| Approved for upload (yes or no) | |
| Name and date | |

Approve it only if every test in parts 1 to 3 and 5, and 4.1 to 4.17, passed. 4.18 can be skipped only
if it isn't offered on your iPad.
