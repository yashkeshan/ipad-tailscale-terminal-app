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
    let onFocus: () -> Void
    let onShortcut: (ShortcutCommand) -> Void

    func makeUIView(context: Context) -> TerminalContainer {
        TerminalContainer()
    }

    func updateUIView(_ container: TerminalContainer, context: Context) {
        session.view.apply(theme: theme, fontSize: fontSize, cursor: cursor)
        session.view.onFocus = onFocus
        session.view.onShortcut = onShortcut
        session.view.accessibilityIdentifier = isFocused ? "terminal" : "terminal-unfocused"
        container.show(session.view, focus: isFocused)
    }
}

final class TerminalContainer: UIView {
    private weak var terminal: PaneTerminalView?
    private var wantsFocus = false

    func show(_ view: PaneTerminalView, focus: Bool) {
        if view.superview !== self {
            terminal?.removeFromSuperview()
            view.removeFromSuperview()
            addSubview(view)
            terminal = view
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
        if let terminal, terminal.superview === self, bounds.width > 0, bounds.height > 0 {
            terminal.frame = bounds.insetBy(dx: 8, dy: 4)
            terminal.positionGhost()
        }
    }
}
