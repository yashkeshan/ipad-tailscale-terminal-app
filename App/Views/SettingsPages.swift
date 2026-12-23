import TotominalKit
import SwiftUI

/// Theme, text and evening colours, under a sample that shows them at once.
struct AppearancePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                TerminalSample(
                    theme: model.theme(systemScheme: colorScheme), fontSize: model.settings.fontSize,
                    cursor: model.settings.cursorShape, cornerRadius: 26)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Sample of the terminal with these settings")
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            Section {
                ToggleRow(
                    title: "Match system appearance", detail: "One theme by day and one by night",
                    isOn: $model.settings.matchSystemAppearance, id: "match-system")
                if model.settings.matchSystemAppearance {
                    themeLink("Light theme", selection: $model.settings.lightThemeID, dark: false, id: "light-theme")
                    themeLink("Dark theme", selection: $model.settings.darkThemeID, dark: true, id: "dark-theme")
                } else {
                    themeLink("Theme", selection: $model.settings.themeID, dark: colorScheme == .dark, id: "theme")
                }
            } header: {
                GroupTitle("Theme")
            }
            .themedRows()
            Section {
                Stepper(
                    "Text size: \(Int(model.settings.fontSize))", value: $model.settings.fontSize,
                    in: AppSettings.fontSizeRange, step: 1)
                    .accessibilityIdentifier("font-size")
                VStack(alignment: .leading, spacing: 10) {
                    Text("Cursor")
                    Picker("Cursor", selection: $model.settings.cursorShape) {
                        Text("Bar").tag(CursorShape.bar)
                        Text("Block").tag(CursorShape.block)
                        Text("Underline").tag(CursorShape.underline)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("cursor-shape")
                }
                .padding(.vertical, 4)
            } header: {
                GroupTitle("Text")
            }
            .themedRows()
            ComfortSettingsSection()
        }
        .themedPage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("appearance-page")
        .navigationTitle("Appearance")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func themeLink(_ title: String, selection: Binding<String>, dark: Bool, id: String) -> some View {
        let theme = Themes.theme(id: selection.wrappedValue)
        return NavigationLink {
            ThemeGallery(selection: selection, darkFirst: dark)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            HStack(spacing: 14) {
                ThemeSwatch(theme: theme)
                RowLabel(title: title, value: theme.name)
            }
        }
        .accessibilityIdentifier(id)
    }
}

/// A theme's ground with three of its colours, small enough for a row.
private struct ThemeSwatch: View {
    let theme: AppTheme

    var body: some View {
        HStack(spacing: 3) {
            ForEach([1, 2, 4], id: \.self) { index in
                Circle().fill(Color(theme.ansi[index])).frame(width: 7, height: 7)
            }
        }
        .frame(width: 38, height: 30)
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color(theme.separator)))
        .accessibilityHidden(true)
    }
}

struct TerminalPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Extra key row", selection: $model.settings.keyRow) {
                    Text("Without a keyboard").tag(KeyRowMode.automatic)
                    Text("Always").tag(KeyRowMode.always)
                    Text("Never").tag(KeyRowMode.never)
                }
                .accessibilityIdentifier("key-row-mode")
                .themedMenu()
            } footer: {
                GroupNote("Esc, Tab, Control and the arrows above the on-screen keyboard.")
            }
            .themedRows()
            Section {
                Picker("Scrollback lines", selection: $model.settings.scrollbackLines) {
                    ForEach([1000, 5000, 10000, 50000], id: \.self) { Text("\($0)").tag($0) }
                }
                .themedMenu()
            } footer: {
                GroupNote("How far back you can scroll. More lines use more memory.")
            }
            .themedRows()
            Section {
                NavigationLink { ShortcutsView() } label: {
                    RowLabel(title: "Keyboard Shortcuts", symbol: "command", tone: .magenta)
                }
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Keyboard and Terminal")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SuggestionsPage: View {
    @Environment(AppModel.self) private var model
    @State private var cleared = false
    @State private var confirming = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ToggleRow(
                    title: "Grey text at the cursor", detail: "Shown when the app is fairly sure. Press → to take it.",
                    isOn: $model.settings.ghostTextEnabled, id: "ghost-toggle")
                ToggleRow(
                    title: "Suggestion bar", detail: "Up to three ideas below the terminal, each with its reason.",
                    isOn: $model.settings.suggestionBarEnabled, id: "bar-toggle")
                ToggleRow(
                    title: "Suggest the next command", detail: "On an empty line, from what you usually do next.",
                    isOn: $model.settings.predictsNextCommand, id: "predicts-toggle")
            } footer: {
                GroupNote("Taking a suggestion types it. Nothing runs until you press Return.")
            }
            .themedRows()
            Section {
                RowLabel(
                    title: "Tools on each computer", symbol: "shippingbox.fill", tone: .cyan,
                    detail: "While you're connected, the app lists the commands that computer has. AI tools such as Claude Code, Codex, Hermes Agent, Gemini CLI and Ollama are suggested only where they are installed.")
            }
            .themedRows()
            Section {
                ActionRow(
                    title: cleared ? "History cleared" : "Clear Command History", symbol: cleared ? "checkmark" : "trash",
                    isDestructive: !cleared, id: "clear-history") { confirming = true }
                    .disabled(cleared)
                    .confirmationDialog("Clear the command history?", isPresented: $confirming, titleVisibility: .visible) {
                        Button("Clear History", role: .destructive) {
                            model.history.clear()
                            cleared = true
                        }
                    } message: {
                        Text("Suggestions start over on every computer. Pinned commands stay.")
                    }
            } footer: {
                GroupNote("Kept on this device only. Lines that look like they hold a password are never saved.")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Suggestions")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AssistantPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let availability = CommandModels.current.availability
        Form {
            Section {
                RowLabel(
                    title: "Apple Intelligence", symbol: "apple.intelligence", tone: .magenta,
                    value: availability == .available ? "Ready" : "Not available")
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("intelligence-status")
            } footer: {
                GroupNote(detail(availability))
            }
            .themedRows()
            Section {
                NavigationLink {
                    PinnedCommandsView()
                } label: {
                    RowLabel(
                        title: "Pinned Commands", symbol: "pin.fill", tone: .yellow,
                        value: model.pinned.isEmpty ? "None" : "\(model.pinned.count)")
                }
                .accessibilityIdentifier("pinned-link")
            } footer: {
                GroupNote("The commands you want at hand. Pin one from the assistant, which opens with ⌘J or the sparkles button.")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Command Assistant")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detail(_ availability: AssistantAvailability) -> String {
        switch availability {
        case .available: "Turns a description into commands, on this device only."
        case .unavailable(let why): "\(why) The assistant still searches your commands."
        }
    }
}

struct SiriPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ToggleRow(title: "Siri and Spotlight", isOn: $model.settings.sharesWithSiri, id: "siri-toggle")
            } footer: {
                GroupNote("Lets Siri, Spotlight and Shortcuts know the names of your computers and your pinned commands, never addresses or user names. Computers without a name are left out.")
            }
            .themedRows()
            Section {
                ForEach([
                    "Connect to a computer in \(AppInfo.name)", "Open the practice shell in \(AppInfo.name)",
                    "Suggest a command in \(AppInfo.name)",
                ], id: \.self) { phrase in
                    Text("“\(phrase)”")
                }
            } header: {
                GroupTitle("Try saying")
            } footer: {
                GroupNote("Siri never runs a command for you.")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Siri and Spotlight")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct SafetyPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ToggleRow(
                    title: "Reconnect when \(AppInfo.name) opens", isOn: $model.settings.reconnectOnLaunch,
                    id: "reconnect-toggle")
            } footer: {
                GroupNote("Your tabs always come back. This also connects the ones that need no password typed. A new or changed server key still waits for you.")
            }
            .themedRows()
            Section {
                Picker("Ask before closing", selection: $model.settings.closeConfirmation) {
                    Text("When busy").tag(CloseConfirmation.whenBusy)
                    Text("Always").tag(CloseConfirmation.always)
                    Text("Never").tag(CloseConfirmation.never)
                }
                .accessibilityIdentifier("close-confirmation")
                .themedMenu()
                ToggleRow(
                    title: "Ask before pasting several lines", detail: "Each line would run as soon as it is pasted.",
                    isOn: $model.settings.confirmMultilinePaste, id: "paste-toggle")
            } header: {
                GroupTitle("Ask first")
            }
            .themedRows()
            Section {
                ToggleRow(
                    title: "Let computers copy to the clipboard", detail: "A program there can put text on it, never read it.",
                    isOn: $model.settings.allowRemoteClipboard, id: "clipboard-toggle")
            } header: {
                GroupTitle("Clipboard")
            }
            .themedRows()
        }
        .themedPage()
        .navigationTitle("Connection and Safety")
        .navigationBarTitleDisplayMode(.inline)
    }
}

// MARK: Lists

struct PinnedCommandsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @State private var problem = ""

    var body: some View {
        List {
            if model.pinned.isEmpty {
                EmptyPage(
                    title: "No pinned commands", symbol: "pin",
                    detail: "Open the command assistant and tap the pin beside a command to keep it here.")
                    .listRowBackground(Color.clear)
            } else {
                Section {
                    ForEach(model.pinned) { pinned in row(pinned.command) }
                } footer: {
                    GroupNote("They are offered first in the assistant, and to Siri if you allow it.")
                }
                .themedRows()
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(Color(theme.danger)).themedRows()
            }
        }
        .themedPage()
        .navigationTitle("Pinned Commands")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ command: String) -> some View {
        HStack(spacing: 12) {
            Text(command)
                .font(.body.monospaced())
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                problem = model.unpin(command) ?? ""
            } label: {
                Image(systemName: "pin.slash").accentText().frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Unpin \(command)")
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { AppPasteboard.string = command }
            Button("Unpin", systemImage: "pin.slash", role: .destructive) { problem = model.unpin(command) ?? "" }
        }
    }
}

struct KnownHostsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @State private var entries: [(hostAndPort: String, fingerprint: String)] = []
    @State private var forgetting: String?
    /// Redraws the list after starting over.
    @State private var damaged = false

    var body: some View {
        List {
            if model.knownHosts.isDamaged {
                Section {
                    ActionRow(
                        title: "Start Over", symbol: "arrow.counterclockwise", isDestructive: true,
                        id: "known-hosts-start-over"
                    ) {
                        model.knownHosts.startOver()
                        damaged = model.knownHosts.isDamaged
                    }
                } footer: {
                    GroupNote("The saved server keys are damaged. Starting over forgets them all, and you'll be asked to check each fingerprint again.")
                }
                .themedRows()
            } else if entries.isEmpty {
                EmptyPage(
                    title: "No trusted computers", symbol: "checkmark.shield",
                    detail: "The first time you connect to a computer you check its fingerprint. It is kept here, so that you're warned if it ever changes.")
                    .listRowBackground(Color.clear)
            }
            if !entries.isEmpty {
                Section {
                    ForEach(entries, id: \.hostAndPort) { entry in row(entry) }
                } footer: {
                    GroupNote("If you forget a computer, you check its fingerprint again the next time you connect.")
                }
                .themedRows()
            }
        }
        .themedPage()
        .navigationTitle("Trusted Computers")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { entries = model.knownHosts.all }
        .confirmationDialog(
            "Forget \(forgetting ?? "this computer")?",
            isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } }),
            titleVisibility: .visible, presenting: forgetting
        ) { entry in
            Button("Forget", role: .destructive) { forget(entry) }
        }
    }

    private func row(_ entry: (hostAndPort: String, fingerprint: String)) -> some View {
        HStack(spacing: 14) {
            IconTile(symbol: "checkmark.shield.fill", tone: .green)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.hostAndPort)
                Text(entry.fingerprint)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color(theme.secondaryText))
                    .textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button("Forget") { forgetting = entry.hostAndPort }
                .accentText()
                .buttonStyle(.borderless)
                .accessibilityLabel("Forget \(entry.hostAndPort)")
        }
        .swipeActions {
            Button("Forget", role: .destructive) { forget(entry.hostAndPort) }
        }
    }

    private func forget(_ entry: String) {
        model.knownHosts.forget(entry: entry)
        entries = model.knownHosts.all
    }
}

// MARK: Themes

struct ThemeGallery: View {
    @Binding var selection: String
    /// Which of the light and dark ones to list first.
    var darkFirst = true

    private var groups: [(title: String, themes: [AppTheme])] {
        let isOwn = { (theme: AppTheme) in theme.id.hasPrefix("totominal-") }
        let own = Themes.all.filter(isOwn).enumerated()
            .sorted { a, b in a.element.isDark == b.element.isDark ? a.offset < b.offset : a.element.isDark == darkFirst }
            .map(\.element)
        let others = Themes.all.filter { !isOwn($0) }
        let light = ("Light", others.filter { !$0.isDark }), dark = ("Dark", others.filter(\.isDark))
        return [("Made for \(AppInfo.name)", own)] + (darkFirst ? [dark, light] : [light, dark])
    }

    var body: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 160), spacing: 12)], alignment: .leading, spacing: 12
            ) {
                ForEach(groups, id: \.title) { group in
                    Section {
                        ForEach(group.themes) { theme in card(theme) }
                    } header: {
                        GroupTitle(group.title).padding(.top, 12)
                    }
                }
            }
            .padding()
        }
        .themedPage()
    }

    private func card(_ theme: AppTheme) -> some View {
        Button {
            selection = theme.id
        } label: {
            ThemeCard(theme: theme, selected: theme.id == selection)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("theme-\(theme.id)")
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(theme.id == selection ? .isSelected : [])
    }
}

private struct ThemeCard: View {
    let theme: AppTheme
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                Text(theme.name)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark.circle.fill") }
            }
            Text("\(Text("me@host").foregroundStyle(Color(theme.ansi[2])))\(Text(":~$ ").foregroundStyle(Color(theme.ansi[4])))ls")
                .font(.footnote.monospaced())
                .lineLimit(1)
            HStack(spacing: 4) {
                ForEach(1..<7, id: \.self) { index in
                    Circle().fill(Color(theme.ansi[index])).frame(width: 14, height: 14)
                }
            }
        }
        .padding(12)
        .foregroundStyle(Color(theme.foreground))
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 14))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(Color(selected ? theme.cursor : theme.separator), lineWidth: selected ? 3 : 1))
    }
}
