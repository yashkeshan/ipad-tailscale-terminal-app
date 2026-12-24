import TotominalKit
import SwiftTerm
import UIKit

/// SwiftTerm's view with the app's theme, ghost text, paste confirmation and focus reporting.
final class PaneTerminalView: TerminalView {
    var onFocus: (() -> Void)?
    /// Returns true if ghost text was accepted, so the key must not reach the shell.
    var onAcceptGhost: (() -> Bool)?
    /// The same for the next word of it only.
    var onAcceptGhostWord: (() -> Bool)?
    var onRiskyPaste: ((String) -> Void)?
    var confirmsRiskyPaste = true
    /// A page is over the terminal. When a menu on the page closes, UIKit gives the keyboard to
    /// the view that had it last, which is this one, so until the page goes it takes no keys.
    var isCovered = false
    /// Command pressed on its own (true), or anything that ends that (false).
    var onCommandHeld: ((Bool) -> Void)?
    private(set) var appliedTheme: AppTheme?
    private var appliedFontSize: Double = 0
    private let ghostLabel = UILabel()
    /// Cells between the cursor and the ghost text, for typed characters not echoed yet.
    private var ghostLead = 0

    /// Rows the view is scrolled back from the newest output.
    var rowsAboveBottom: Int {
        guard let shown = terminalContentSnapshot(region: .viewport), let top = shown.rows.first?.absoluteRow
        else { return 0 }
        return max(0, shown.liveTopRow - top)
    }

    /// Goes to the newest output and follows it from there.
    func showNewest() {
        scrollTo(row: .max, notifyAccessibility: false)
    }

    /// `clear` erases the history too. SwiftTerm then leaves the view where the erased lines
    /// were, below all that is left, so the screen stays empty until something else scrolls.
    func leaveErasedHistory() {
        guard contentSize.height > bounds.height, !canScroll else { return }
        showNewest()
    }

    /// Resizing can make UIKit move the view to the bottom, so put back where the user was.
    /// At the bottom, SwiftTerm stays put if the height changes by less than a row, which would
    /// cut off part of the last line.
    func keepingScrollPosition(_ resize: () -> Void) {
        let above = rowsAboveBottom
        resize()
        layoutIfNeeded()
        guard above > 0 else {
            if canScroll { showNewest() }
            return
        }
        guard rowsAboveBottom != above else { return }
        scrollTo(row: .max, notifyAccessibility: false)
        scrollUp(lines: above)
    }

    override var canBecomeFirstResponder: Bool { !isCovered && super.canBecomeFirstResponder }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        #if DEBUG
        if became, isCovered { TestLog.shared.add("focus under a page") }
        #endif
        if became { onFocus?() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        onCommandHeld?(false)
        return super.resignFirstResponder()
    }

    // MARK: Keys

    private static func isCommandPress(_ press: UIPress) -> Bool {
        guard let key = press.key else { return false }
        return key.keyCode == .keyboardLeftGUI || key.keyCode == .keyboardRightGUI || key.modifierFlags.contains(.command)
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        let onlyCommand = presses.count == 1 && (presses.first?.key?.keyCode == .keyboardLeftGUI
            || presses.first?.key?.keyCode == .keyboardRightGUI)
        #if DEBUG
        TestLog.shared.presses(presses, "down")
        #endif
        onCommandHeld?(onlyCommand)
        // ⌃Tab and the like: SwiftTerm would keep them, so the shortcut would never run.
        if presses.count == 1, let key = presses.first?.key,
           (superview as? TerminalContainer)?.runShortcut(for: key) == true {
            return
        }
        // Command keys belong to the app. A program that turns on the kitty keyboard
        // protocol would otherwise receive them, so SwiftTerm is skipped then, and only then.
        if !keyboardEnhancementFlags.isEmpty, presses.allSatisfy(Self.isCommandPress) {
            next?.pressesBegan(presses, with: event)
            return
        }
        if presses.count == 1, let key = presses.first?.key, key.keyCode == .keyboardRightArrow {
            let held = key.modifierFlags.intersection([.command, .control, .alternate, .shift])
            // ⌥→ takes one word. Without dimmed text both keys go to the shell.
            if held.isEmpty, onAcceptGhost?() == true { return }
            if held == .alternate, onAcceptGhostWord?() == true { return }
        }
        super.pressesBegan(presses, with: event)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        onCommandHeld?(false)
        super.touchesBegan(touches, with: event)
    }

    // SwiftTerm's own copy and paste use the general clipboard directly.
    override func paste(_ sender: Any?) {
        let text = AppPasteboard.string
        #if DEBUG
        TestLog.shared.add("paste, clipboard \(text == nil ? "empty" : "has text")")
        #endif
        guard let text else { return }
        if confirmsRiskyPaste, ShellText.pasteNeedsConfirmation(text) {
            onRiskyPaste?(text)
        } else {
            pasteText(text)
        }
    }

    override func copy(_ sender: Any?) {
        #if DEBUG
        TestLog.shared.add("copy")
        #endif
        if let text = getSelection(), !text.isEmpty { AppPasteboard.string = text }
        clearSelection()
    }

    override func selectAll(_ sender: Any?) {
        #if DEBUG
        TestLog.shared.add("select all")
        #endif
        super.selectAll(sender)
    }

    func showGhost(_ text: String, lead: Int = 0) {
        ghostLead = lead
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
        // The text stays where it will be once the echo has moved the cursor.
        let cell = ("0" as NSString).size(withAttributes: [.font: ghostLabel.font as Any]).width
        let x = caret.minX + CGFloat(ghostLead) * cell
        let width = min(ghostLabel.intrinsicContentSize.width, max(0, bounds.width - x))
        ghostLabel.frame = CGRect(x: x, y: caret.minY, width: width, height: caret.height)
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
