import TotominalKit
import SwiftTerm
import UIKit

/// SwiftTerm's view with the app's theme and focus reporting.
final class PaneTerminalView: TerminalView {
    var onFocus: (() -> Void)?
    private(set) var appliedTheme: AppTheme?
    private var appliedFontSize: Double = 0

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?() }
        return became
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
