import TotominalKit
import SwiftUI

extension EnvironmentValues {
    /// The theme of everything around the terminal. A host's own theme only affects its tabs.
    @Entry var appTheme: AppTheme = Themes.theme(id: "totominal-dusk")
    /// Whether the window has room for the sidebar beside the terminal, splits and tabs in the
    /// bar: on an iPad unless the window is narrow, and on an open iPhone Duo. Set once for the
    /// window, because a sidebar's own size class is always compact.
    @Entry var isRoomy = false
    /// Set for a sheet of several pages, so that each of them can close it.
    @Entry var closeSheet: CloseSheet?
}

/// Closes a sheet. Equal for the same sheet, so that its pages aren't redrawn for nothing.
struct CloseSheet: Equatable {
    /// The identifier of the button.
    let id: String
    let action: @MainActor () -> Void

    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Colours a scrolling page with the theme. Bars keep the system glass.
struct ThemedPage: ViewModifier {
    @Environment(\.appTheme) private var theme
    @Environment(\.closeSheet) private var closeSheet

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .background(Color(theme.background).ignoresSafeArea())
            .foregroundStyle(Color(theme.text))
            // Sheets don't inherit the tint of the view that shows them.
            .tint(Color(theme.accent))
            .toolbar {
                if let closeSheet {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", action: closeSheet.action).accessibilityIdentifier(closeSheet.id)
                    }
                }
            }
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
