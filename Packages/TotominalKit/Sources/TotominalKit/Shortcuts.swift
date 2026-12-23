/// Every keyboard command of the app, in one table. The menu bar, the shortcuts panel and
/// the help text are built from it, so they can't drift apart.
public enum ShortcutCommand: String, CaseIterable, Sendable {
    case settings
    case newTab, newWindow, addHost, closePane, closeTab, closeWindow, reopenClosedTab
    case copy, paste, selectAll, find, findNext, findPrevious, useSelectionForFind, clear
    case startOfLine, endOfLine, deleteToStartOfLine
    case biggerText, smallerText, actualSize, toggleSidebar, pageUp, pageDown, scrollToTop, scrollToBottom
    case splitRight, splitDown, nextPane, previousPane, focusLeft, focusRight, focusUp, focusDown
    case enlargePane, assistant
    case interrupt, reconnect, disconnect
    case nextTab, previousTab, tab1, tab2, tab3, tab4, tab5, tab6, tab7, tab8, lastTab
    case help, shortcuts

    /// The position for `tab1` to `tab8`, and 9 for the last tab.
    public var tabNumber: Int? {
        let tabs: [ShortcutCommand] = [.tab1, .tab2, .tab3, .tab4, .tab5, .tab6, .tab7, .tab8, .lastTab]
        return tabs.firstIndex(of: self).map { $0 + 1 }
    }
}

public enum ShortcutMenu: String, CaseIterable, Sendable {
    case app = "App", file = "File", edit = "Edit", view = "View", shell = "Shell", window = "Window", help = "Help"
}

public struct KeyCombination: Hashable, Sendable {
    public enum Key: Hashable, Sendable {
        case character(Character)
        case left, right, up, down, delete, tab, enter
    }

    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)
    }

    public var key: Key
    public var modifiers: Modifiers

    public init(_ key: Key, _ modifiers: Modifiers = .command) {
        self.key = key
        self.modifiers = modifiers
    }

    public init(_ character: Character, _ modifiers: Modifiers = .command) {
        self.init(.character(character), modifiers)
    }

    /// Apple's order: Control, Option, Shift, Command, then the key.
    public var symbols: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key {
        case .character(let character): text += character == "-" ? "−" : character.uppercased()
        case .left: text += "←"
        case .right: text += "→"
        case .up: text += "↑"
        case .down: text += "↓"
        case .delete: text += "⌫"
        case .tab: text += "⇥"
        case .enter: text += "↩"
        }
        return text
    }
}

public struct Shortcut: Identifiable, Sendable {
    public var command: ShortcutCommand
    public var title: String
    public var menu: ShortcutMenu
    public var keys: KeyCombination?
    /// Other combinations that do the same, left out of the menu so it isn't listed twice.
    public var alternates: [KeyCombination]
    /// Whether the alternates are shown to the user.
    public var listsAlternates: Bool
    /// Provided by the system's own menu item rather than one of ours.
    public var isSystem: Bool

    public var id: ShortcutCommand { command }

    init(
        _ command: ShortcutCommand, _ title: String, _ menu: ShortcutMenu, _ keys: KeyCombination?,
        alternates: [KeyCombination] = [], listsAlternates: Bool = true, isSystem: Bool = false
    ) {
        self.command = command
        self.title = title
        self.menu = menu
        self.keys = keys
        self.alternates = alternates
        self.listsAlternates = listsAlternates
        self.isSystem = isSystem
    }
}

public enum Shortcuts {
    public static let all: [Shortcut] = [
        // iPadOS can take ⌘, for its own Settings app, so it is accepted but not listed.
        Shortcut(.settings, "Settings…", .app, KeyCombination(",", [.option, .command]),
                 alternates: [KeyCombination(",")], listsAlternates: false),

        Shortcut(.newTab, "New Tab", .file, KeyCombination("t")),
        Shortcut(.newWindow, "New Window", .file, KeyCombination("n")),
        Shortcut(.addHost, "Add Computer…", .file, KeyCombination("n", [.shift, .command])),
        Shortcut(.closePane, "Close Pane", .file, KeyCombination("w")),
        Shortcut(.closeTab, "Close Tab", .file, KeyCombination("w", [.option, .command])),
        Shortcut(.closeWindow, "Close Window", .file, KeyCombination("w", [.shift, .command])),
        Shortcut(.reopenClosedTab, "Reopen Closed Tab", .file, KeyCombination("t", [.shift, .command])),

        Shortcut(.copy, "Copy", .edit, KeyCombination("c"), isSystem: true),
        Shortcut(.paste, "Paste", .edit, KeyCombination("v"), isSystem: true),
        Shortcut(.selectAll, "Select All", .edit, KeyCombination("a"), isSystem: true),
        Shortcut(.find, "Find…", .edit, KeyCombination("f"), isSystem: true),
        Shortcut(.findNext, "Find Next", .edit, KeyCombination("g"), isSystem: true),
        Shortcut(.findPrevious, "Find Previous", .edit, KeyCombination("g", [.shift, .command]), isSystem: true),
        Shortcut(.useSelectionForFind, "Use Selection for Find", .edit, KeyCombination("e"), isSystem: true),
        Shortcut(.clear, "Clear", .edit, KeyCombination("k")),
        Shortcut(.startOfLine, "Start of Line", .edit, KeyCombination(.left)),
        Shortcut(.endOfLine, "End of Line", .edit, KeyCombination(.right)),
        Shortcut(.deleteToStartOfLine, "Delete to Start of Line", .edit, KeyCombination(.delete)),

        Shortcut(.biggerText, "Bigger Text", .view, KeyCombination("+"), alternates: [KeyCombination("=")]),
        Shortcut(.smallerText, "Smaller Text", .view, KeyCombination("-")),
        Shortcut(.actualSize, "Actual Size", .view, KeyCombination("0")),
        Shortcut(.toggleSidebar, "Show or Hide Sidebar", .view, KeyCombination("s", [.control, .command])),
        Shortcut(.pageUp, "Page Up", .view, KeyCombination(.up)),
        Shortcut(.pageDown, "Page Down", .view, KeyCombination(.down)),
        Shortcut(.scrollToTop, "Scroll to Top", .view, KeyCombination(.up, [.shift, .command])),
        Shortcut(.scrollToBottom, "Scroll to Bottom", .view, KeyCombination(.down, [.shift, .command])),

        Shortcut(.splitRight, "Split Right", .shell, KeyCombination("d")),
        Shortcut(.splitDown, "Split Down", .shell, KeyCombination("d", [.shift, .command])),
        Shortcut(.nextPane, "Next Pane", .shell, KeyCombination("]")),
        Shortcut(.previousPane, "Previous Pane", .shell, KeyCombination("[")),
        Shortcut(.focusLeft, "Focus Pane Left", .shell, KeyCombination(.left, [.option, .command])),
        Shortcut(.focusRight, "Focus Pane Right", .shell, KeyCombination(.right, [.option, .command])),
        Shortcut(.focusUp, "Focus Pane Above", .shell, KeyCombination(.up, [.option, .command])),
        Shortcut(.focusDown, "Focus Pane Below", .shell, KeyCombination(.down, [.option, .command])),
        Shortcut(.enlargePane, "Enlarge or Restore Pane", .shell, KeyCombination(.enter, [.shift, .command])),
        Shortcut(.assistant, "Command Assistant", .shell, KeyCombination("j")),
        Shortcut(.interrupt, "Interrupt", .shell, KeyCombination(".")),
        Shortcut(.reconnect, "Reconnect", .shell, KeyCombination("r")),
        Shortcut(.disconnect, "Disconnect", .shell, nil),

        Shortcut(.nextTab, "Next Tab", .window, KeyCombination("]", [.shift, .command]),
                 alternates: [KeyCombination(.tab, .control)]),
        Shortcut(.previousTab, "Previous Tab", .window, KeyCombination("[", [.shift, .command]),
                 alternates: [KeyCombination(.tab, [.control, .shift])]),
        Shortcut(.tab1, "Tab 1", .window, KeyCombination("1")),
        Shortcut(.tab2, "Tab 2", .window, KeyCombination("2")),
        Shortcut(.tab3, "Tab 3", .window, KeyCombination("3")),
        Shortcut(.tab4, "Tab 4", .window, KeyCombination("4")),
        Shortcut(.tab5, "Tab 5", .window, KeyCombination("5")),
        Shortcut(.tab6, "Tab 6", .window, KeyCombination("6")),
        Shortcut(.tab7, "Tab 7", .window, KeyCombination("7")),
        Shortcut(.tab8, "Tab 8", .window, KeyCombination("8")),
        Shortcut(.lastTab, "Last Tab", .window, KeyCombination("9")),

        Shortcut(.help, "Help", .help, KeyCombination("/", [.option, .command])),
        Shortcut(.shortcuts, "Keyboard Shortcuts", .help, KeyCombination("/")),
    ]

    public static func of(_ command: ShortcutCommand) -> Shortcut {
        // Every case is in the table; a test checks it.
        all.first { $0.command == command }!
    }

    /// The command for a key pressed without Command. The terminal view would send such a
    /// key to the shell before the system looked for a shortcut, so it asks here first.
    public static func withoutCommand(
        _ key: KeyCombination.Key, _ modifiers: KeyCombination.Modifiers
    ) -> ShortcutCommand? {
        let pressed = KeyCombination(key, modifiers)
        guard !modifiers.contains(.command) else { return nil }
        return all.first { $0.keys == pressed || $0.alternates.contains(pressed) }?.command
    }

    public static func inMenu(_ menu: ShortcutMenu) -> [Shortcut] {
        all.filter { $0.menu == menu }
    }

    /// Keys the app never takes: they go to the program in the terminal.
    public static let sentToShell: [(keys: String, meaning: String)] = [
        ("⌃A ⌃E", "Start and end of line"),
        ("⌃C", "Interrupt"),
        ("⌃D", "End of input"),
        ("⌃K ⌃U ⌃W", "Delete to the end, to the start, or a word"),
        ("⌃L", "Redraw the screen"),
        ("⌃R ⌃Z", "Search history, suspend"),
        ("⌃[", "Escape, for keyboards without an Esc key"),
        ("⌥← ⌥→ ⌥⌫", "Move or delete by word"),
        ("⇥ ⇧⇥", "The shell's own completion"),
        ("F1 to F12", "Function keys"),
    ]
}
