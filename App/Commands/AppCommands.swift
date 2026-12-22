import TotominalKit
import SwiftUI

extension FocusedValues {
    @Entry var windowState: WindowState?
}

/// The menu bar. Items are disabled when they can't act, never removed.
struct AppCommands: Commands {
    let model: AppModel
    @FocusedValue(\.windowState) private var window
    @Environment(\.openWindow) private var openWindow

    private var hasPane: Bool { window?.workspace.focusedPane != nil }

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Tab") { window?.open(window?.workspace.focusedPane?.target ?? .practice) }
                .keyboardShortcut("t")
                .disabled(window == nil)
            Button("New Window") { openWindow(id: "main") }
                .keyboardShortcut("n")
            Button("Add Host…") { window?.editingHost = .empty }
                .disabled(window == nil)
            Divider()
            Button("Close Pane") { window?.closeFocusedPane() }
                .keyboardShortcut("w")
                .disabled(!hasPane)
            Button("Close Tab") { window?.closeSelectedTab() }
                .keyboardShortcut("w", modifiers: [.command, .option])
                .disabled(!hasPane)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { window?.showingSettings = true }
                .keyboardShortcut(",")
                .disabled(window == nil)
        }
        CommandGroup(after: .toolbar) {
            Button("Bigger Text") { model.adjustFontSize(1) }
                .keyboardShortcut("+")
            Button("Smaller Text") { model.adjustFontSize(-1) }
                .keyboardShortcut("-")
            Button("Actual Size") { model.settings.fontSize = AppSettings.defaultFontSize }
                .keyboardShortcut("0")
        }
        CommandMenu("Shell") {
            Button("Split Right") { window?.split(.horizontal) }
                .keyboardShortcut("d")
                .disabled(window?.canSplit != true)
            Button("Split Down") { window?.split(.vertical) }
                .keyboardShortcut("d", modifiers: [.command, .shift])
                .disabled(window?.canSplit != true)
            Button("Next Pane") { window?.workspace.cyclePane(by: 1) }
                .keyboardShortcut("]")
                .disabled(!hasPane)
            Button("Previous Pane") { window?.workspace.cyclePane(by: -1) }
                .keyboardShortcut("[")
                .disabled(!hasPane)
            Button("Next Tab") { window?.workspace.cycleTab(by: 1) }
                .keyboardShortcut("]", modifiers: [.command, .shift])
                .disabled(!hasPane)
            Button("Previous Tab") { window?.workspace.cycleTab(by: -1) }
                .keyboardShortcut("[", modifiers: [.command, .shift])
                .disabled(!hasPane)
            ForEach(1..<10, id: \.self) { number in
                Button(number == 9 ? "Last Tab" : "Tab \(number)") { window?.workspace.selectTab(number: number) }
                    .keyboardShortcut(KeyEquivalent(Character(String(number))))
                    .disabled(!hasPane)
            }
            Divider()
            Button("Find…") { window?.showingFind = true }
                .keyboardShortcut("f")
                .disabled(!hasPane)
            Button("Find Next") { findAgain(backwards: false) }
                .keyboardShortcut("g")
                .disabled(!hasPane)
            Button("Find Previous") { findAgain(backwards: true) }
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .disabled(!hasPane)
            Button("Clear") { window?.focusedSession?.clear() }
                .keyboardShortcut("k")
                .disabled(!hasPane)
            Button("Reconnect") { window?.focusedSession?.connect() }
                .keyboardShortcut("r")
                .disabled(!hasPane)
        }
        CommandGroup(replacing: .help) {
            Button("Help") { window?.showingHelp = true }
                .keyboardShortcut("?")
                .disabled(window == nil)
        }
    }

    private func findAgain(backwards: Bool) {
        guard let window else { return }
        if !window.showingFind {
            window.showingFind = true
            return
        }
        window.focusedSession?.findAgain(backwards: backwards)
    }
}
