import TotominalKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var historyCleared = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form {
                Section("Appearance") {
                    Toggle("Match system appearance", isOn: $model.settings.matchSystemAppearance)
                        .accessibilityIdentifier("match-system")
                    if model.settings.matchSystemAppearance {
                        themeLink("Light theme", selection: $model.settings.lightThemeID, id: "light-theme")
                        themeLink("Dark theme", selection: $model.settings.darkThemeID, id: "dark-theme")
                    } else {
                        themeLink("Theme", selection: $model.settings.themeID, id: "theme")
                    }
                    Stepper(
                        "Text size: \(Int(model.settings.fontSize))", value: $model.settings.fontSize,
                        in: AppSettings.fontSizeRange, step: 1)
                        .accessibilityIdentifier("font-size")
                    Picker("Cursor", selection: $model.settings.cursorShape) {
                        Text("Bar").tag(CursorShape.bar)
                        Text("Block").tag(CursorShape.block)
                        Text("Underline").tag(CursorShape.underline)
                    }
                    .themedMenu()
                }
                .themedRows()
                ComfortSettingsSection()
                Section {
                    Toggle("Reconnect when \(AppInfo.name) opens", isOn: $model.settings.reconnectOnLaunch)
                        .accessibilityIdentifier("reconnect-toggle")
                } header: {
                    Text("On opening")
                } footer: {
                    Text("Your tabs always come back. This also connects the ones that need no password typed. A new or changed server key still waits for you.")
                }
                .themedRows()
                Section("Suggestions") {
                    Toggle("Grey text at the cursor", isOn: $model.settings.ghostTextEnabled)
                        .accessibilityIdentifier("ghost-toggle")
                    Toggle("Suggestion bar", isOn: $model.settings.suggestionBarEnabled)
                        .accessibilityIdentifier("bar-toggle")
                    Toggle("Suggest the next command", isOn: $model.settings.predictsNextCommand)
                        .accessibilityIdentifier("predicts-toggle")
                    Button(historyCleared ? "History cleared" : "Clear Command History") {
                        model.history.clear()
                        historyCleared = true
                    }
                    .accessibilityIdentifier("clear-history")
                }
                .themedRows()
                Section {
                    NavigationLink("Pinned Commands") { PinnedCommandsView() }
                        .accessibilityIdentifier("pinned-link")
                    LabeledContent("Apple Intelligence", value: intelligenceStatus)
                        .accessibilityIdentifier("intelligence-status")
                } header: {
                    Text("Command assistant")
                } footer: {
                    Text(intelligenceDetail)
                }
                .themedRows()
                Section {
                    Toggle("Siri and Spotlight", isOn: $model.settings.sharesWithSiri)
                        .accessibilityIdentifier("siri-toggle")
                } footer: {
                    Text("Lets Siri, Spotlight and Shortcuts know the names of your computers and your pinned commands, never addresses or user names. Computers without a name are left out.")
                }
                .themedRows()
                Section("Keyboard and terminal") {
                    Picker("Extra key row", selection: $model.settings.keyRow) {
                        Text("Without a keyboard").tag(KeyRowMode.automatic)
                        Text("Always").tag(KeyRowMode.always)
                        Text("Never").tag(KeyRowMode.never)
                    }
                    .accessibilityIdentifier("key-row-mode")
                    .themedMenu()
                    Picker("Scrollback lines", selection: $model.settings.scrollbackLines) {
                        ForEach([1000, 5000, 10000, 50000], id: \.self) { Text("\($0)").tag($0) }
                    }
                    .themedMenu()
                }
                .themedRows()
                Section("Safety") {
                    Picker("Ask before closing", selection: $model.settings.closeConfirmation) {
                        Text("When busy").tag(CloseConfirmation.whenBusy)
                        Text("Always").tag(CloseConfirmation.always)
                        Text("Never").tag(CloseConfirmation.never)
                    }
                    .accessibilityIdentifier("close-confirmation")
                    .themedMenu()
                    Toggle("Ask before pasting several lines", isOn: $model.settings.confirmMultilinePaste)
                        .accessibilityIdentifier("paste-toggle")
                    Toggle("Let computers copy to the clipboard", isOn: $model.settings.allowRemoteClipboard)
                    NavigationLink("Trusted Computers") { KnownHostsView() }
                        .accessibilityIdentifier("known-hosts")
                }
                .themedRows()
                Section("Help") {
                    NavigationLink("Help") { HelpView() }.accessibilityIdentifier("help-link")
                    NavigationLink("Keyboard Shortcuts") { ShortcutsView() }.accessibilityIdentifier("shortcuts-link")
                    Link("Get Support", destination: AppInfo.support).accessibilityIdentifier("support-link")
                }
                .themedRows()
                Section("About") {
                    NavigationLink("Privacy Policy") { PrivacyView() }.accessibilityIdentifier("privacy-link")
                    NavigationLink("Terms of Use") { TermsView() }.accessibilityIdentifier("terms-link")
                    NavigationLink("Acknowledgements") { AcknowledgementsView() }.accessibilityIdentifier("acknowledgements-link")
                    NavigationLink("About \(AppInfo.name)") { AboutView() }.accessibilityIdentifier("about-link")
                }
                .themedRows()
            }
            .themedPage()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings-form")
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("settings-done")
                }
            }
        }
    }

    private var intelligenceStatus: String {
        CommandModels.current.availability == .available ? "Ready" : "Not available"
    }

    private var intelligenceDetail: String {
        switch CommandModels.current.availability {
        case .available: "Turns a description into commands, on this device only."
        case .unavailable(let why): "\(why) The assistant still searches your commands."
        }
    }

    private func themeLink(_ title: String, selection: Binding<String>, id: String) -> some View {
        NavigationLink {
            ThemeGallery(selection: selection)
                .navigationTitle(title)
        } label: {
            LabeledContent(title, value: Themes.theme(id: selection.wrappedValue).name)
        }
        .accessibilityIdentifier(id)
    }
}

private struct PinnedCommandsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @State private var problem = ""

    var body: some View {
        List {
            if model.pinned.isEmpty {
                Text("No pinned commands yet. Open the command assistant and tap the pin beside one.")
                    .themedRows()
            }
            ForEach(model.pinned) { pinned in
                Text(pinned.command)
                    .font(.body.monospaced())
                    .swipeActions {
                        Button("Unpin", role: .destructive) { problem = model.unpin(pinned.command) ?? "" }
                    }
                    .contextMenu {
                        Button("Copy", systemImage: "doc.on.doc") { AppPasteboard.string = pinned.command }
                        Button("Unpin", systemImage: "pin.slash", role: .destructive) {
                            problem = model.unpin(pinned.command) ?? ""
                        }
                    }
                    .themedRows()
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(Color(theme.danger)).themedRows()
            }
        }
        .themedPage()
        .navigationTitle("Pinned Commands")
    }
}

struct ThemeGallery: View {
    @Binding var selection: String

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 12)], spacing: 12) {
                ForEach(Themes.all) { theme in
                    Button {
                        selection = theme.id
                    } label: {
                        ThemePreview(theme: theme, selected: theme.id == selection)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("theme-\(theme.id)")
                    .accessibilityLabel(theme.name)
                    .accessibilityAddTraits(theme.id == selection ? .isSelected : [])
                }
            }
            .padding()
        }
        .themedPage()
    }
}

private struct ThemePreview: View {
    let theme: AppTheme
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(theme.name).font(.subheadline.weight(.semibold))
                Spacer()
                if selected { Image(systemName: "checkmark.circle.fill") }
            }
            Text("\(Text("me@host").foregroundStyle(Color(theme.ansi[2])))\(Text(":~$ ").foregroundStyle(Color(theme.ansi[4])))ls")
                .font(.footnote.monospaced())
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
                .strokeBorder(selected ? Color(theme.cursor) : Color.secondary.opacity(0.3), lineWidth: selected ? 3 : 1))
    }
}

private struct KnownHostsView: View {
    @Environment(AppModel.self) private var model
    @State private var entries: [(hostAndPort: String, fingerprint: String)] = []
    /// Redraws the list after starting over.
    @State private var damaged = false

    var body: some View {
        List {
            if model.knownHosts.isDamaged {
                Section {
                    Button("Start Over", role: .destructive) {
                        model.knownHosts.startOver()
                        damaged = model.knownHosts.isDamaged
                    }
                    .accessibilityIdentifier("known-hosts-start-over")
                } footer: {
                    Text("The saved server keys are damaged. Starting over forgets them all, and you'll be asked to check each fingerprint again.")
                }
                .themedRows()
            } else if entries.isEmpty {
                Text("No trusted computers yet.").themedRows()
            }
            ForEach(entries, id: \.hostAndPort) { entry in
                VStack(alignment: .leading) {
                    Text(entry.hostAndPort)
                    Text(entry.fingerprint).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .swipeActions {
                    Button("Forget", role: .destructive) {
                        model.knownHosts.forget(entry: entry.hostAndPort)
                        entries = model.knownHosts.all
                    }
                }
                .themedRows()
            }
        }
        .themedPage()
        .navigationTitle("Trusted Computers")
        .onAppear { entries = model.knownHosts.all }
    }
}
