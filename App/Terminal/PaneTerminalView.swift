import TotominalKit
import SwiftTerm
import UIKit

/// SwiftTerm's view with the app's theme, ghost text, paste confirmation and focus reporting.
final class PaneTerminalView: TerminalView {
    var onFocus: (() -> Void)?
    /// Returns true if ghost text was accepted, so the key must not reach the shell.
    var onAcceptGhost: (() -> Bool)?
    var onRiskyPaste: ((String) -> Void)?
    var confirmsRiskyPaste = true
    /// A shortcut the view takes itself, ahead of the text system.
    var onShortcut: ((ShortcutCommand) -> Void)?
    /// Command pressed on its own (true), or anything that ends that (false).
    var onCommandHeld: ((Bool) -> Void)?
    private(set) var appliedTheme: AppTheme?
    private var appliedFontSize: Double = 0
    private let ghostLabel = UILabel()

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        return became
    }

    // MARK: Keys

    /// Combinations the text system would otherwise use, and the alternates that are left
    /// out of the menu. They have no title, so they are not listed twice.
    private static let ownCommands: [(ShortcutCommand, KeyCombination)] = {
        let first: [ShortcutCommand] = [
            .startOfLine, .endOfLine, .deleteToStartOfLine, .pageUp, .pageDown, .scrollToTop, .scrollToBottom,
            .focusLeft, .focusRight, .focusUp, .focusDown, .interrupt,
        ]
        return first.compactMap { command in Shortcuts.of(command).keys.map { (command, $0) } }
            + Shortcuts.all.flatMap { shortcut in shortcut.alternates.map { (shortcut.command, $0) } }
    }()

    override var keyCommands: [UIKeyCommand]? {
        let mine = Self.ownCommands.map { command, keys -> UIKeyCommand in
            let input: String = switch keys.key {
            case .character(let character): String(character)
            case .left: UIKeyCommand.inputLeftArrow
            case .right: UIKeyCommand.inputRightArrow
            case .up: UIKeyCommand.inputUpArrow
            case .down: UIKeyCommand.inputDownArrow
            case .delete: UIKeyCommand.inputDelete
            case .tab: "\t"
            }
            var flags = UIKeyModifierFlags()
            if keys.modifiers.contains(.control) { flags.insert(.control) }
            if keys.modifiers.contains(.option) { flags.insert(.alternate) }
            if keys.modifiers.contains(.shift) { flags.insert(.shift) }
            if keys.modifiers.contains(.command) { flags.insert(.command) }
            let keyCommand = UIKeyCommand(
                action: #selector(runShortcut(_:)), input: input, modifierFlags: flags, propertyList: command.rawValue)
            keyCommand.wantsPriorityOverSystemBehavior = true
            return keyCommand
        }
        return (super.keyCommands ?? []) + mine
    }

    @objc private func runShortcut(_ sender: UIKeyCommand) {
        if let raw = sender.propertyList as? String, let command = ShortcutCommand(rawValue: raw) {
            onShortcut?(command)
        }
    }

    private static func isCommandPress(_ press: UIPress) -> Bool {
        guard let key = press.key else { return false }
        return key.keyCode == .keyboardLeftGUI || key.keyCode == .keyboardRightGUI || key.modifierFlags.contains(.command)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let onlyCommand = presses.count == 1 && (presses.first?.key?.keyCode == .keyboardLeftGUI
            || presses.first?.key?.keyCode == .keyboardRightGUI)
        onCommandHeld?(onlyCommand)
        // Command keys belong to the app. SwiftTerm is skipped, because a program that turns
        // on the kitty keyboard protocol would otherwise receive them and the menu would not.
        if presses.allSatisfy(Self.isCommandPress) {
            next?.pressesBegan(presses, with: event)
            return
        }
        if presses.count == 1, let key = presses.first?.key, key.keyCode == .keyboardRightArrow,
           key.modifierFlags.intersection([.command, .control, .alternate, .shift]).isEmpty,
           onAcceptGhost?() == true {
            return
        }
        super.pressesBegan(presses, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onCommandHeld?(false)
        super.touchesBegan(touches, with: event)
    }

    // SwiftTerm's own copy and paste use the general clipboard directly.
    override func paste(_ sender: Any?) {
        guard let text = AppPasteboard.current.string else { return }
        if confirmsRiskyPaste, ShellText.pasteNeedsConfirmation(text) {
            onRiskyPaste?(text)
        } else {
            pasteText(text)
        }
    }

    override func copy(_ sender: Any?) {
        if let text = getSelection(), !text.isEmpty { AppPasteboard.current.string = text }
        clearSelection()
    }

    func showGhost(_ text: String) {
        if ghostLabel.superview == nil {
            ghostLabel.isUserInteractionEnabled = false
            ghostLabel.lineBreakMode = .byClipping
            addSubview(ghostLabel)
        }
        ghostLabel.text = text
        ghostLabel.isHidden = text.isEmpty
        positionGhost()
    }

    func positionGhost() {
        guard !ghostLabel.isHidden else { return }
        let caret = caretFrame
        ghostLabel.font = font
        ghostLabel.textColor = appliedTheme.map { UIColor($0.ghost) } ?? .secondaryLabel
        let width = min(ghostLabel.intrinsicContentSize.width, max(0, bounds.width - caret.minX))
        ghostLabel.frame = CGRect(x: caret.minX, y: caret.minY, width: width, height: caret.height)
        bringSubviewToFront(ghostLabel)
    }

    func apply(theme: AppTheme, fontSize: Double, cursor: CursorShape) {
        if appliedFontSize != fontSize {
            appliedFontSize = fontSize
            font = UIFont.monospacedSystemFont(ofSize: CGFloat(fontSize), weight: .regular)
        }
        switch cursor {
        case .bar: setCursorStyle(.steadyBar)
        case .block: setCursorStyle(.steadyBlock)
        case .underline: setCursorStyle(.steadyUnderline)
        }
        guard appliedTheme != theme else { return }
        appliedTheme = theme
        installColors(theme.ansi.map { SwiftTerm.Color(red8: UInt16($0.r), green8: UInt16($0.g), blue8: UInt16($0.b)) })
        nativeForegroundColor = UIColor(theme.foreground)
        nativeBackgroundColor = UIColor(theme.background)
        // `nativeBackgroundColor` colours the layer. SwiftTerm clears its drawing to
        // show that through, so the view must stay transparent and have no opaque
        // background of its own.
        isOpaque = false
        caretColor = UIColor(theme.cursor)
        caretTextColor = UIColor(theme.cursorText)
        selectedTextBackgroundColor = UIColor(theme.selectionBackground)
        selectedTextForegroundColor = UIColor(theme.selectionForeground)
        indicatorStyle = theme.isDark ? .white : .black
        keyboardAppearance = theme.isDark ? .dark : .light
    }
}
