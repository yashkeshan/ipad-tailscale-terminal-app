import SwiftUI
import UIKit

/// Forces light or dark for the whole window, sheets included, or leaves it to the system.
///
/// `preferredColorScheme(nil)` can stop a window following later system changes, so the
/// window's own override is used instead.
struct WindowStyle: UIViewRepresentable {
    let style: UIUserInterfaceStyle
    /// Told which scene the window belongs to, so it can be closed.
    var onScene: (UIWindowScene) -> Void = { _ in }

    func makeUIView(context: Context) -> StyleView {
        let view = StyleView()
        view.isUserInteractionEnabled = false
        view.onScene = onScene
        return view
    }

    func updateUIView(_ view: StyleView, context: Context) {
        view.style = style
    }

    final class StyleView: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { apply() }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            apply()
        }

        var onScene: (UIWindowScene) -> Void = { _ in }

        private func apply() {
            if let scene = window?.windowScene { onScene(scene) }
            if let window, window.overrideUserInterfaceStyle != style {
                window.overrideUserInterfaceStyle = style
            }
        }
    }
}
