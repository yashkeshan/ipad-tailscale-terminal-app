# Testing Totominal on a real iPad

This covers what the simulator can't prove. Allow about 45 minutes. Parts 1 to 3 work offline;
part 4 needs a computer you can reach over SSH.

Mark each test **Pass**, **Fail** or **Skip**. For a failure, write down what you saw instead
and take a screenshot. Every command here is harmless: `echo`, `stty size`, `sleep` and `exit`.
Don't put addresses, user names or passwords in this file, because the repository is public.

| Fill in | |
| --- | --- |
| Date | |
| iPad model and iPadOS version | |
| Keyboard model | |
| Commit tested (`git rev-parse --short HEAD`) | |

## Before you start

You need the iPad with iPadOS 26 or later, a keyboard with a ⌘ key, a USB cable, and the Mac
with Xcode signed in.

1. Connect the iPad to the Mac with the cable. If asked, tap **Trust** on the iPad.
2. On the Mac, open `Totominal.xcodeproj` in Xcode.
3. Choose the **Totominal** scheme and your iPad at the top of the window.
4. In the project's **Signing & Capabilities** tab, choose your team for the **Totominal** target.
   This changes the project file on your Mac only. Don't commit it.
5. On the iPad, turn on **Settings > Privacy & Security > Developer Mode** if Xcode asks for it.
   The iPad restarts.
6. In Xcode, choose **Product > Run**. Totominal opens on the iPad.
7. In Xcode, choose **Product > Stop**, then open Totominal from the Home Screen. That way you
   test it as a user would.
8. Connect the keyboard and check that it types in Notes.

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
| 2.9 | Press ⌘+ three times, then ⌘0 | The text grows, then returns to normal | |
| 2.10 | Type `half` and press ⌃C, then `half` and ⌘. | Both show `^C` and a new prompt | |
| 2.11 | Copy one line of text in Notes, then press ⌘V in Totominal | The text is pasted | |
| 2.12 | Copy two lines in Notes, then press ⌘V in Totominal | Totominal asks before pasting. Choose **Cancel** | |
| 2.13 | Press ⌘N | A second Totominal window opens | |

## Part 3: Remembering settings

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 3.1 | In Settings, turn off **Match system appearance**, choose the **Dracula** theme and make the text bigger | The whole app changes colour | |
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
| 4.1 | Tap **Add Host**. Enter the address, port 22 and your user name, choose **Password**, and tap **Save**. Then tap the host | It asks for the password | |
| 4.2 | Enter a wrong password on purpose, and continue | The first-connection question shows a fingerprint | |
| 4.3 | Compare it with the list from the computer. Only if it matches, tap **Trust and Connect** | The sign-in is rejected, with a clear message | |
| 4.4 | Tap **Reconnect** and enter the right password. Turn on **Save password on this device** | You get the computer's prompt, with no fingerprint question | |
| 4.5 | Type `echo hello-$((40+2))` | `hello-42` | |
| 4.6 | Type `stty size`, turn the iPad, and type it again | The two sizes differ | |
| 4.7 | Press ⌘T and open the same host again. Type `sleep 20; echo done` there, then go back to the first tab and type `echo free` | `free` appears at once; `done` appears later in the other tab | |
| 4.8 | Type `cd ` and wait | Folder names from the computer are suggested | |
| 4.9 | Swipe Totominal away and open it again. Tap **Connect** or **Reconnect** in the tab | It connects without asking for the password or the fingerprint | |
| 4.10 | Switch to another app for 10 seconds and come back | The session still works | |
| 4.11 | Type `exit` | It says the shell ended and offers **Reconnect** | |

### Signing in with a key

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 4.12 | Edit the host, choose **Key**, tap **Manage Keys**, name a key and tap **Generate Ed25519 Key** | The key is listed | |
| 4.13 | Open the key and tap **Copy Command**. Run that command once in a session on the computer | It finishes with no error | |
| 4.14 | Choose the key for the host, save, and connect | It signs in with no password | |
| 4.15 | Repeat 4.12 to 4.14 with **Generate in Secure Enclave (P-256)** | It signs in with no password | |

### Over Tailscale (optional)

| # | Do this | You should see | Result |
| --- | --- | --- | --- |
| 4.16 | Turn off Wi-Fi so the iPad uses mobile data or another network. Connect Tailscale, then connect to the computer's `100.x` address | You get the computer's prompt | |
| 4.17 | If the computer uses Tailscale SSH, add it with **Tailscale SSH** chosen | It signs in, or shows a link to approve in the browser | |

## Tidy up

1. On the computer, remove the test keys: open `~/.ssh/authorized_keys` in a text editor and
   delete only the lines you added in 4.13 and 4.15.
2. Turn **Remote Login** off again if it was off before.
3. In Totominal, delete the test hosts and keys you don't want to keep.

## Result

| | |
| --- | --- |
| Tests passed / failed / skipped | |
| Failures (test number and what you saw) | |
| Approved for upload (yes or no) | |
| Name and date | |

Approve it only if every test in parts 1 to 3, and 4.1 to 4.14, passed. 4.15 can be skipped only
if it isn't offered on your iPad.
