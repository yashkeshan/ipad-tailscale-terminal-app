import TotominalKit
import SwiftUI

/// The shortcut list shown over a pane while Command is held.
struct HeldShortcuts: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        NavigationStack { ShortcutsView() }
            .frame(maxWidth: 480, maxHeight: 640)
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(theme.secondaryText).opacity(0.4)))
            .padding()
            .allowsHitTesting(false)
    }
}
