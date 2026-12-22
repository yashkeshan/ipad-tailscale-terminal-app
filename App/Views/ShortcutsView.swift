import TotominalKit
import SwiftUI

/// Every shortcut, grouped as in the menu bar, and the keys that go to the shell.
struct ShortcutsView: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        List {
            ForEach(ShortcutMenu.allCases, id: \.self) { menu in
                Section(menu.rawValue) {
                    ForEach(Shortcuts.inMenu(menu)) { shortcut in
                        row(shortcut.title, keys(shortcut))
                    }
                }
                .themedRows()
            }
            Section("Sent to the shell") {
                ForEach(Shortcuts.sentToShell, id: \.keys) { entry in
                    row(entry.meaning, entry.keys)
                }
            }
            .themedRows()
        }
        .themedPage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shortcuts-list")
        .navigationTitle("Keyboard Shortcuts")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func keys(_ shortcut: Shortcut) -> String {
        ((shortcut.keys.map { [$0] } ?? []) + (shortcut.listsAlternates ? shortcut.alternates : [])).map(\.symbols).joined(separator: "  or  ")
    }

    private func row(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer(minLength: 12)
            Text(keys)
                .font(.body.monospaced())
                .foregroundStyle(Color(theme.secondaryText))
                .multilineTextAlignment(.trailing)
        }
        .accessibilityElement(children: .combine)
    }
}
