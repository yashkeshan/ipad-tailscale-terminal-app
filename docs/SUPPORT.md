# Totominal support

**Ask for help privately:** use the
[support form](https://www.yashkeshan.com/products/totominal/support), which reaches the developer.

**Report a problem in the code:**
[open an issue](https://github.com/yashkeshan/ipad-tailscale-terminal-app/issues). Issues are
public, so please leave out passwords, private keys and addresses you want to keep private.

## Try it without a computer

Open **Practice shell**. It is simulated and works offline, so nothing you type is executed.
Type `help` to see its commands.

## Connect to a computer

1. The computer must run an SSH server. On a Mac, turn on **Remote Login** in System Settings
   under General > Sharing. On Linux, install and start OpenSSH.
2. In Totominal, choose **Add a computer** and follow the steps, or tap **Enter details myself**
   for a plain form with its name or IP address and your user name.
3. Choose a password, a key, or Tailscale SSH.
4. The first time you connect, compare the fingerprint with the one on the computer before
   you trust it.

**Away from home?** Connect your device to your VPN first. With Tailscale, open the Tailscale
app, then use the computer's machine name or its `100.x` address in Totominal.

## Common problems

| What you see | What to try |
| --- | --- |
| The computer can't be found | Check the name, and that your VPN is connected. Try the IP address |
| The connection is refused | The SSH server isn't running, or the port is wrong |
| The connection times out | The computer may be asleep, or a firewall may be blocking it |
| Sign-in is rejected | Check the user name. For a key, run the install command shown in **Keys** on the computer |
| The server's key has changed | Expected if the computer was reinstalled. Otherwise don't connect until you know why |
| Sessions drop when you switch apps | The system suspends apps in the background. Turn on **Resume with tmux** for that computer |
| The assistant says Apple Intelligence isn't available | It needs a device that supports it, turned on in the Settings app. Searching your commands works without it |
| The app asks before closing though nothing is running | It can't always tell with an unusual prompt. Change **Ask before closing** in Settings > Connection and Safety |
| The colours change in the evening | Turn **Warmer colours** off in Settings > Appearance |
| A tool you installed isn't suggested | The list is read when you connect. Reconnect, and check that the tool's folder is in your shell's `PATH` |

## Not supported

RSA keys, key files protected by a passphrase, and keyboard-interactive sign-in such as
one-time codes.

Totominal is not made by or affiliated with Tailscale.
