import SwiftTerm

/// The emulator options the app uses.
public enum TerminalDefaults {
    public static var options: TerminalOptions {
        var options = TerminalOptions.default
        // SwiftTerm's default blinking cursor is an animation that never ends. Start steady;
        // only a program that asks for a blinking cursor gets one.
        options.cursorStyle = .steadyBar
        // A server must never make the terminal read files or shared memory on this device
        // (Kitty graphics file transmission).
        options.kittyGraphics.localMediaPolicy = []
        options.kittyGraphics.trustedTemporaryDirectory = nil
        return options
    }
}
