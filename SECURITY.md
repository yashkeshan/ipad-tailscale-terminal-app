# Security

Please report a vulnerability privately through **Security > Report a vulnerability** on the
GitHub repository, not in a public issue. Include what an attacker needs, what they gain and
how to reproduce it. Never send real keys or passwords.

## What the app treats as untrusted

Everything a server sends: terminal output, banners, window titles, file names and branch
names. Suggestions containing control characters are dropped and the rest are shell quoted;
only `http` and `https` links open; remote programs cannot read the clipboard, cannot write it
unless you allow it, and cannot make the terminal load files on your device.
