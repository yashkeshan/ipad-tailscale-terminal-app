import TotominalKit
import SwiftUI
import UIKit

extension FocusedValues {
    @Entry var windowState: WindowState?
}

extension KeyCombination {
    var keyboardShortcut: KeyboardShortcut {
        let equivalent: KeyEquivalent = switch key {
        case .character(let character): KeyEquivalent(character)
        case .left: .leftArrow
        case .right: .rightArrow
        case .up: .upArrow
        case .down: .downArrow
        case .delete: .delete
        case .tab: .tab
        case .enter: .return
        }
        var flags = EventModifiers()
        if modifiers.contains(.control) { flags.insert(.control) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.command) { flags.insert(.command) }
        return KeyboardShortcut(equivalent, modifiers: flags)
    }
}

/// The menu bar, built from the shortcut table. Items are disabled when they can't act,
/// never removed. Copy, Paste, Select All and the Find items are the system's own: adding
/// ours beside them makes UIKit reject the whole group. `TerminalContainer` answers them,
/// and has every other shortcut too while a terminal has the focus.
struct AppCommands: Commands {
    let model: AppModel
    @FocusedValue(\.windowState) private var window
    @Environment(\.openWindow) private var openWindow
    @Environment(\.supportsMultipleWindows) private var supportsMultipleWindows

    // Only coarse conditions disable an item: a menu that lags behind a connection's state
    // would swallow its shortcut.
    private var hasPane: Bool { window?.workspace.focusedPane != nil }
    private var hasSplit: Bool { (window?.workspace.selected?.root.panes.count ?? 0) > 1 }
    private var tabCount: Int { window?.workspace.tabs.count ?? 0 }
    /// An iPhone Duo has splits, and can open windows, only while it is open.
    private var hasRoom: Bool {
        UIDevice.current.userInterfaceIdiom != .phone || window?.isCompact == false
    }

    var body: some Commands {
        CommandGroup(replacing: .appSettings) {
            item(.settings)
        }
        CommandGroup(replacing: .newItem) {
            item(.newTab)
            Button(Shortcuts.of(.newWindow).title) { openWindow(id: "main") }
                .keyboardShortcut(Shortcuts.of(.newWindow).keys?.keyboardShortcut)
                .disabled(!supportsMultipleWindows || !hasRoom)
            item(.addHost)
            Menu("Open Computer in New Tab") {
                ForEach(model.hosts) { host in
                    Button(host.displayName) { window?.open(.host(host.id)) }
                }
            }
            .disabled(window == nil || model.hosts.isEmpty)
            Divider()
            item(.closePane, enabled: hasPane)
            item(.closeTab, enabled: hasPane)
            item(.closeWindow, enabled: supportsMultipleWindows)
            item(.reopenClosedTab)
        }
        CommandGroup(after: .textEditing) {
            item(.clear, enabled: hasPane)
            Divider()
            item(.startOfLine, enabled: hasPane)
            item(.endOfLine, enabled: hasPane)
            item(.deleteToStartOfLine, enabled: hasPane)
        }
        CommandGroup(after: .toolbar) {
            item(.biggerText)
            item(.smallerText)
            item(.actualSize)
            item(.toggleSidebar)
            Divider()
            item(.pageUp, enabled: hasPane)
            item(.pageDown, enabled: hasPane)
            item(.scrollToTop, enabled: hasPane)
            item(.scrollToBottom, enabled: hasPane)
        }
        CommandMenu(ShortcutMenu.shell.rawValue) {
            item(.splitRight, enabled: hasPane && hasRoom)
            item(.splitDown, enabled: hasPane && hasRoom)
            item(.nextPane, enabled: hasSplit)
            item(.previousPane, enabled: hasSplit)
            item(.focusLeft, enabled: hasSplit)
            item(.focusRight, enabled: hasSplit)
            item(.focusUp, enabled: hasSplit)
            item(.focusDown, enabled: hasSplit)
            item(.enlargePane, enabled: hasSplit)
            Divider()
            item(.assistant)
            item(.interrupt, enabled: hasPane)
            item(.reconnect, enabled: hasPane)
            item(.disconnect, enabled: hasPane)
        }
        CommandGroup(after: .windowArrangement) {
            item(.nextTab, enabled: tabCount > 1)
            item(.previousTab, enabled: tabCount > 1)
            ForEach([ShortcutCommand.tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8], id: \.self) { command in
                item(command, enabled: tabCount >= (command.tabNumber ?? 1))
            }
            item(.lastTab, enabled: tabCount > 0)
        }
        CommandGroup(replacing: .help) {
            item(.help)
            item(.shortcuts)
        }
    }

    private func item(_ command: ShortcutCommand, enabled: Bool = true) -> some View {
        let shortcut = Shortcuts.of(command)
        return Button(shortcut.title) { window?.perform(command) }
            .keyboardShortcut(shortcut.keys?.keyboardShortcut)
            .disabled(window == nil || !enabled)
    }
}
