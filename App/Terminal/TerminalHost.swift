import TotominalKit
import SwiftUI
import UIKit

/// Puts a session's terminal view into the SwiftUI tree.
struct TerminalHost: UIViewRepresentable {
    let session: PaneSession
    let theme: AppTheme
    let fontSize: Double
    let cursor: CursorShape
    let isFocused: Bool
    let isCovered: Bool
    let onFocus: () -> Void
    let onShortcut: (ShortcutCommand) -> Void

    func makeUIView(context: Context) -> TerminalContainer {
        TerminalContainer()
    }

    func updateUIView(_ container: TerminalContainer, context: Context) {
        session.view.apply(theme: theme, fontSize: fontSize, cursor: cursor)
        session.view.onFocus = onFocus
        session.view.isCovered = isCovered
        container.onShortcut = { [weak session] command in
            session?.commandKey(held: false)
            onShortcut(command)
        }
        container.onCommandReleased = { [weak session] in session?.commandKey(held: false) }
        session.view.accessibilityIdentifier = isFocused ? "terminal" : "terminal-unfocused"
        container.show(session.view, focus: isFocused)
    }
}

/// The terminal view's parent, and so next after it in the responder chain. SwiftTerm
/// doesn't let a subclass add actions or see key releases, so both happen here.
final class TerminalContainer: UIView {
    var onShortcut: ((ShortcutCommand) -> Void)?
    var onCommandReleased: (() -> Void)?
    private weak var terminal: PaneTerminalView?
    private var wantsFocus = false
    private var narrowing: Task<Void, Never>?
    /// The terminal has its size from here, rather than from where it was before.
    private var hasLaidOut = false

    // MARK: Shortcuts

    /// Every shortcut, so that they work even if the menu bar rejects a group. They have no
    /// titles, so nothing is listed twice, and the first responder chain is asked before
    /// the menu, so nothing runs twice. New Window is left to the menu.
    private static let shortcuts: [(ShortcutCommand, KeyCombination)] = Shortcuts.all
        .filter { $0.command != .newWindow }
        .flatMap { shortcut in
            ((shortcut.keys.map { [$0] } ?? []) + shortcut.alternates).map { (shortcut.command, $0) }
        }

    override var keyCommands: [UIKeyCommand]? {
        #if DEBUG
        if UITestSupport.isActive {
            // For the UI tests only: a key nothing else uses, to see that keys arrive.
            let prime = UIKeyCommand(
                action: #selector(primed), input: "p", modifierFlags: [.control, .alternate, .command])
            prime.wantsPriorityOverSystemBehavior = true
            return tableKeyCommands + [prime]
        }
        #endif
        return tableKeyCommands
    }

    /// Runs the shortcut for a key without Command, if there is one. The terminal view asks
    /// before SwiftTerm, which would send the key to the shell and pass nothing on.
    func runShortcut(for key: UIKey) -> Bool {
        let flags = key.modifierFlags
        guard !flags.contains(.command), let onShortcut else { return false }
        let pressed: KeyCombination.Key
        switch key.keyCode {
        case .keyboardTab: pressed = .tab
        case .keyboardLeftArrow: pressed = .left
        case .keyboardRightArrow: pressed = .right
        case .keyboardUpArrow: pressed = .up
        case .keyboardDownArrow: pressed = .down
        case .keyboardDeleteOrBackspace: pressed = .delete
        default:
            let characters = key.charactersIgnoringModifiers.lowercased()
            guard characters.count == 1, let character = characters.first else { return false }
            pressed = .character(character)
        }
        // Caps Lock and the number pad flag don't change which shortcut it is.
        var modifiers = KeyCombination.Modifiers()
        if flags.contains(.control) { modifiers.insert(.control) }
        if flags.contains(.alternate) { modifiers.insert(.option) }
        if flags.contains(.shift) { modifiers.insert(.shift) }
        guard let command = Shortcuts.withoutCommand(pressed, modifiers) else { return false }
        onShortcut(command)
        return true
    }

    #if DEBUG
    @objc private func primed() {
        TestLog.shared.prime()
    }
    #endif

    private var tableKeyCommands: [UIKeyCommand] {
        Self.shortcuts.map { command, keys -> UIKeyCommand in
            let input: String = switch keys.key {
            case .character(let character): String(character)
            case .left: UIKeyCommand.inputLeftArrow
            case .right: UIKeyCommand.inputRightArrow
            case .up: UIKeyCommand.inputUpArrow
            case .down: UIKeyCommand.inputDownArrow
            case .delete: UIKeyCommand.inputDelete
            case .tab: "\t"
            case .enter: "\r"
            }
            var flags = UIKeyModifierFlags()
            if keys.modifiers.contains(.control) { flags.insert(.control) }
            if keys.modifiers.contains(.option) { flags.insert(.alternate) }
            if keys.modifiers.contains(.shift) { flags.insert(.shift) }
            if keys.modifiers.contains(.command) { flags.insert(.command) }
            let keyCommand: UIKeyCommand
            if let action = Self.standardAction(command) {
                keyCommand = UIKeyCommand(action: action, input: input, modifierFlags: flags)
            } else {
                keyCommand = UIKeyCommand(
                    action: #selector(runShortcut(_:)), input: input, modifierFlags: flags,
                    propertyList: command.rawValue)
            }
            keyCommand.wantsPriorityOverSystemBehavior = true
            return keyCommand
        }
    }

    /// Copy, Paste and Select All reach the terminal view, the first responder. The Find
    /// actions pass it by and arrive here.
    private static func standardAction(_ command: ShortcutCommand) -> Selector? {
        switch command {
        case .copy: #selector(UIResponderStandardEditActions.copy(_:))
        case .paste: #selector(UIResponderStandardEditActions.paste(_:))
        case .selectAll: #selector(UIResponderStandardEditActions.selectAll(_:))
        case .find: #selector(UIResponderStandardEditActions.find(_:))
        case .findNext: #selector(UIResponderStandardEditActions.findNext(_:))
        case .findPrevious: #selector(UIResponderStandardEditActions.findPrevious(_:))
        case .useSelectionForFind: #selector(UIResponderStandardEditActions.useSelectionForFind(_:))
        default: nil
        }
    }

    @objc private func runShortcut(_ sender: UIKeyCommand) {
        if let raw = sender.propertyList as? String, let command = ShortcutCommand(rawValue: raw) {
            onShortcut?(command)
        }
    }

    override func find(_ sender: Any?) { onShortcut?(.find) }
    override func findNext(_ sender: Any?) { onShortcut?(.findNext) }
    override func findPrevious(_ sender: Any?) { onShortcut?(.findPrevious) }
    override func useSelectionForFind(_ sender: Any?) { onShortcut?(.useSelectionForFind) }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        switch action {
        case #selector(UIResponderStandardEditActions.find(_:)),
             #selector(UIResponderStandardEditActions.findNext(_:)),
             #selector(UIResponderStandardEditActions.findPrevious(_:)),
             #selector(UIResponderStandardEditActions.useSelectionForFind(_:)):
            onShortcut != nil
        default:
            super.canPerformAction(action, withSender: sender)
        }
    }

    // MARK: Releasing Command

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        noticeCommandRelease(presses)
        super.pressesEnded(presses, with: event)
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        noticeCommandRelease(presses)
        super.pressesCancelled(presses, with: event)
    }

    private func noticeCommandRelease(_ presses: Set<UIPress>) {
        #if DEBUG
        TestLog.shared.presses(presses, "up")
        #endif
        if presses.contains(where: { $0.key?.keyCode == .keyboardLeftGUI || $0.key?.keyCode == .keyboardRightGUI }) {
            onCommandReleased?()
        }
    }

    #if DEBUG
    /// Where the view really is, for the tests: rows above the newest, and points left below.
    override var accessibilityValue: String? {
        get {
            guard UITestSupport.isActive, let terminal else { return nil }
            let below = terminal.contentSize.height - terminal.bounds.height - terminal.contentOffset.y
            return "\(terminal.rowsAboveBottom) \(Int(max(0, below).rounded()))"
        }
        set {}
    }
    #endif

    // MARK: Layout

    func show(_ view: PaneTerminalView, focus: Bool) {
        if view.superview !== self {
            terminal?.removeFromSuperview()
            view.removeFromSuperview()
            addSubview(view)
            terminal = view
            clipsToBounds = true
            accessibilityIdentifier = "terminal-place"
            hasLaidOut = false
            wantsFocus = false
            setNeedsLayout()
        }
        let gained = focus && !wantsFocus
        wantsFocus = focus
        if gained { takeFocus() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if wantsFocus { takeFocus() }
    }

    private func takeFocus() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.wantsFocus, self.window != nil, let terminal = self.terminal else { return }
            _ = terminal.becomeFirstResponder()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if let terminal, hasLaidOut, bounds.width > 0, terminalFrame.width < terminal.frame.width {
            place(width: terminal.frame.width)
            if narrowing == nil {
                narrowing = Task { [weak self] in
                    try? await Task.sleep(for: Self.passingWidth)
                    guard let self, !Task.isCancelled else { return }
                    self.narrowing = nil
                    self.place(width: self.terminalFrame.width)
                }
            }
        } else {
            narrowing?.cancel()
            narrowing = nil
            place(width: terminalFrame.width)
        }
    }

    /// SwiftTerm cuts the line being typed when the terminal gets narrower, and leaves it to the
    /// program to draw it again. Turning or folding the device and opening the sidebar go through
    /// widths that last only an instant. If the width then ends where it began, no program hears
    /// of it and the line stays cut. So a narrower width must last this long before it counts.
    private static let passingWidth = Duration.milliseconds(200)

    private var terminalFrame: CGRect { bounds.insetBy(dx: 8, dy: 4) }

    private func place(width: Double) {
        guard let terminal, terminal.superview === self, bounds.width > 0, bounds.height > 0 else { return }
        var frame = terminalFrame
        frame.size.width = width
        if terminal.frame != frame {
            terminal.keepingScrollPosition { terminal.frame = frame }
        }
        hasLaidOut = true
        terminal.positionGhost()
    }
}
