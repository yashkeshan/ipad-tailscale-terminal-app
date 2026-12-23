import TotominalKit
import SwiftUI

extension EnvironmentValues {
    /// The theme of everything around the terminal. A host's own theme only affects its tabs.
    @Entry var appTheme: AppTheme = Themes.theme(id: "totominal-dusk")
}

/// Colours a scrolling page with the theme. Bars keep the system glass.
struct ThemedPage: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(theme.background).ignoresSafeArea())
            .foregroundStyle(Color(theme.text))
            // Sheets don't inherit the tint of the view that shows them.
            .tint(Color(theme.accent))
    }
}

/// Colours the rows of a list or form section.
struct ThemedRows: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content.listRowBackground(Color(theme.surface))
    }
}

/// A menu keeps the colour it was first shown in, so another theme needs a new one.
struct ThemedMenu: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content.id(theme.id)
    }
}

/// The text of a button filled with the accent colour.
struct ProminentLabel: View {
    @Environment(\.appTheme) private var theme
    let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title).foregroundStyle(Color(theme.onAccent))
    }
}

extension View {
    func themedPage() -> some View { modifier(ThemedPage()) }
    func themedRows() -> some View { modifier(ThemedRows()) }
    func themedMenu() -> some View { modifier(ThemedMenu()) }
}
