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
    private(set) var appliedTheme: AppTheme?
    private var appliedFontSize: Double = 0
    private let ghostLabel = UILabel()

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        return became
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if presses.count == 1, let key = presses.first?.key, key.keyCode == .keyboardRightArrow,
           key.modifierFlags.intersection([.command, .control, .alternate, .shift]).isEmpty,
           onAcceptGhost?() == true {
            return
        }
        super.pressesBegan(presses, with: event)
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
