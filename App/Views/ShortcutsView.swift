import TotominalKit
import SwiftUI

/// Every shortcut, grouped as in the menu bar, and the keys that go to the shell.
struct ShortcutsView: View {
    var body: some View {
        List {
            ForEach(ShortcutMenu.allCases, id: \.self) { menu in
                Section {
                    // One without keys is only in the menu.
                    ForEach(Shortcuts.inMenu(menu).filter { $0.keys != nil }) { shortcut in
                        row(shortcut.title, keys(shortcut))
                    }
                } header: {
                    GroupTitle(menu.rawValue)
                }
                .themedRows()
            }
            Section {
                ForEach(Shortcuts.sentToShell, id: \.keys) { entry in
                    row(entry.meaning, entry.keys)
                }
            } header: {
                GroupTitle("Sent to the shell")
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
        ((shortcut.keys.map { [$0] } ?? []) + (shortcut.listsAlternates ? shortcut.alternates : [])).map(\.symbols).joined(separator: " or ")
    }

    private func row(_ title: String, _ keys: String) -> some View {
        // The keys go below a title that leaves them no room.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                Text(title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                KeyCaps(keys)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(title)
                KeyCaps(keys)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
