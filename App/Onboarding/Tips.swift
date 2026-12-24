import TotominalKit
import SwiftUI
import TipKit
import UIKit

struct SuggestionTip: Tip {
    var title: Text { Text("Take a suggestion") }
    var message: Text? { Text("Tap one below the terminal, or press → for the grey text. Nothing runs until you press Return.") }
    var image: Image? { Image(systemName: "text.cursor") }
}

struct SplitTip: Tip {
    var title: Text { Text("Work side by side") }
    var message: Text? { Text("Use Split at the top to watch one thing while you do another.") }
    var image: Image? { Image(systemName: "rectangle.split.2x1") }
}

struct CloseTip: Tip {
    var title: Text { Text("Close what you're done with") }
    var message: Text? { Text("Each tab and pane has a close button. You're asked first if something is running.") }
    var image: Image? { Image(systemName: "xmark") }
}

struct AssistantTip: Tip {
    var title: Text { Text("Ask for a command") }
    var message: Text? { Text("Describe what you want to do, or search your history, with ⌘J or the sparkles button.") }
    var image: Image? { Image(systemName: "sparkles") }
}

/// The tips of the practice shell, shown one at a time by `PracticeTipCard`.
@MainActor
enum PracticeTips {
    /// A phone has no splits, or only while it is open, and a tip with nowhere to appear would
    /// hold up the rest.
    private static let group: TipGroup = {
        if UIDevice.current.userInterfaceIdiom == .phone {
            return TipGroup(.ordered) {
                SuggestionTip()
                CloseTip()
                AssistantTip()
            }
        }
        return TipGroup(.ordered) {
            SuggestionTip()
            SplitTip()
            CloseTip()
            AssistantTip()
        }
    }()

    private static var isOff: Bool {
        #if DEBUG
        return UITestSupport.isActive
        #else
        return false
        #endif
    }

    static func configure() {
        guard !isOff else { return }
        try? Tips.configure()
    }

    static func current(for target: PaneTarget?) -> (any Tip)? {
        guard !isOff, target == .practice else { return nil }
        return group.currentTip
    }

    /// Call when the user does what a tip describes, so the next one can show.
    static func used(_ tip: some Tip) {
        guard !isOff else { return }
        tip.invalidate(reason: .actionPerformed)
    }
}

/// The current tip in a corner of the practice shell. A card rather than a popover, because
/// a popover would take the keyboard away from someone who is typing.
struct PracticeTipCard: View {
    @Environment(\.appTheme) private var theme
    let target: PaneTarget?

    var body: some View {
        if let tip = PracticeTips.current(for: target) {
            card(tip)
                .tipBackground(Color(theme.surface))
                .tint(Color(theme.accent))
                .frame(maxWidth: 360)
                .padding(16)
        }
    }

    private func card(_ tip: some Tip) -> AnyView {
        AnyView(TipView(tip))
    }
}
