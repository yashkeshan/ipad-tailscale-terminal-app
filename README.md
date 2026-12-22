# Totominal

An open source SSH terminal for iPad and iPhone. It reaches your own computers over the
network the device is already on, including a VPN such as Tailscale. Totominal is not made
by or affiliated with Tailscale.

## Build and install with Xcode

You need Xcode 26 or later. Nothing has to be generated or installed first.

1. Clone this repository and open `Totominal.xcodeproj`.
2. When Xcode asks about the SwiftTerm package plugin, choose **Trust & Enable**.
3. Select the **Totominal** target, open **Signing & Capabilities** and choose your **Team**.
   Automatic signing is already on and no team is committed. If the bundle identifier is
   taken under your account, change it there.
4. Pick your device or a simulator and press **Run**.

From the command line, add `-skipPackagePluginValidation` to `xcodebuild`.

To upload to App Store Connect, choose **Any iOS Device** as the destination, then
**Product > Archive** and **Distribute App**.

## Tests

On Linux, `scripts/test-linux.sh` runs the package tests, including SSH against throwaway
servers that listen on `127.0.0.1` only. CI also runs the app's UI tests on iOS simulators.

## Licence

MIT. See `LICENSE`.
