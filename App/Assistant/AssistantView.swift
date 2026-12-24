import TotominalKit
import SwiftUI

/// Search pinned commands, history and the catalogue, or describe a task. "Use" types the
/// command at the prompt and never presses Return.
struct AssistantView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let window: WindowState

    @State private var query = ""
    @State private var answers: [OfferedCommand] = []
    @State private var asking = false
    @State private var failure: String?
    @State private var answered = false
    @State private var request: Task<Void, Never>?
    @State private var note = ""
    /// A command was typed and the sheet is on its way out, so it stays as it was.
    @State private var used = false
    @FocusState private var typing: Bool

    private let commandModel = CommandModels.current

    private var session: PaneSession? { window.focusedSession }

    /// Why a command can only be copied right now, or nil when it can be typed.
    private var copyOnlyReason: String? {
        guard let controller = session?.controller else { return "Open a computer or the practice shell to use a command." }
        // Reading this redraws the sheet when the terminal changes.
        _ = controller.outputRevision
        if controller.state != .connected { return "Not connected, so you can only copy." }
        if controller.isBusy { return "A program is running, so you can only copy." }
        if controller.currentText?.isEmpty == false { return "The command line isn't empty, so you can only copy." }
        if !controller.canInsert { return "The command line isn't ready, so you can only copy." }
        return nil
    }

    private var matches: AssistantMatches.Result {
        var history: [HistoryEntry] = []
        switch session?.target {
        case .practice: history = model.history.entries(host: "practice")
        case .host(let id): history = model.history.entries(host: id.uuidString)
        case nil: break
        }
        var found = AssistantMatches.find(
            query, pinned: model.pinned.map(\.command), history: history,
            context: session?.controller.context ?? RemoteContext())
        // What the model already offered isn't listed twice.
        let offered = Set(answers.map(\.command))
        found.pinned.removeAll { offered.contains($0.command) }
        found.history.removeAll { offered.contains($0.command) }
        found.tools.removeAll { offered.contains($0.command) }
        found.catalogue.removeAll { offered.contains($0.command) }
        return found
    }

    var body: some View {
        let found = matches
        let reason = used ? nil : copyOnlyReason
        // One filled button: the first command on screen, when it can be used.
        let first = (answers + found.pinned + found.history + found.tools + found.catalogue).first
        let filled = reason == nil && first?.warning == nil ? first?.command : nil
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("What do you want to do?").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                Spacer()
                Button { window.showingAssistant = false } label: {
                    Image(systemName: "xmark")
                        .font(.footnote.bold())
                        .foregroundStyle(Color(theme.secondaryText))
                        .frame(width: 30, height: 30)
                        .background(Color(theme.surface), in: Circle())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("assistant-close")
            }
            .padding(.horizontal, 16)
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").accentText().accessibilityHidden(true)
                TextField(
                    "Describe it, or type part of a command", text: $query,
                    prompt: Text("Describe it, or type part of a command").foregroundStyle(Color(theme.secondaryText)))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($typing)
                    .submitLabel(.search)
                    .onSubmit(ask)
                    .accessibilityIdentifier("assistant-field")
                if !query.isEmpty {
                    Button {
                        query = ""
                        typing = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(Color(theme.secondaryText))
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                    .accessibilityIdentifier("assistant-clear")
                }
            }
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(theme.accent), lineWidth: 1))
                .padding(.horizontal, 16)
            if let reason {
                Text(reason).font(.footnote).padding(.horizontal, 16).accessibilityIdentifier("assistant-reason")
            }
            List {
                intelligence(reason: reason, filled: filled)
                section("Pinned", found.pinned, reason: reason, filled: filled)
                section("From your history", found.history, reason: reason, filled: filled)
                section("AI tools on this computer", found.tools, reason: reason, filled: filled)
                section("Commands", found.catalogue, reason: reason, filled: filled)
                if query.isEmpty {
                    examples
                } else if found.isEmpty && answers.isEmpty && !asking {
                    Text("Nothing you've used matches.")
                        .foregroundStyle(Color(theme.secondaryText))
                        .themedRows()
                }
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.interactively)
            VStack(alignment: .leading, spacing: 4) {
                if !note.isEmpty {
                    Text(note).accessibilityIdentifier("assistant-note")
                }
                Text(reason == nil
                    ? "“Use” types the command. Nothing runs until you press Return."
                    : "Nothing is run for you.")
            }
            .font(.footnote)
            .foregroundStyle(Color(theme.secondaryText))
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
        .padding(.top, 12)
        .themedPage()
        .onAppear {
            query = window.assistantQuery
            typing = true
            session?.controller.lookUpCommands()
            PracticeTips.used(AssistantTip())
        }
        // Siri can hand over new words while the sheet is open.
        .onChange(of: window.assistantQuery) { _, words in query = words }
        .onChange(of: query) { forget() }
        .onDisappear { request?.cancel() }
    }

    /// What can be asked, for someone who has never asked before.
    private var examples: some View {
        Section {
            ForEach(["Find the largest files here", "See what uses the most memory", "Follow a log file"], id: \.self) { words in
                Button { query = words } label: {
                    HStack(spacing: 12) {
                        Text(words).accentText().frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "arrow.up.left")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Color(theme.secondaryText))
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 36)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        } header: {
            GroupTitle("Try asking")
        }
        .themedRows()
    }

    // MARK: Apple Intelligence

    @ViewBuilder private func intelligence(reason: String?, filled: String?) -> some View {
        switch commandModel.availability {
        case .unavailable(let why):
            Text(why)
                .font(.footnote)
                .accessibilityIdentifier("assistant-unavailable")
                .themedRows()
        case .available:
            if asking {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Asking Apple Intelligence…")
                }
                .themedRows()
            } else if let failure {
                VStack(alignment: .leading, spacing: 8) {
                    Text(failure).accessibilityIdentifier("assistant-error")
                    Button("Retry", action: ask)
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("assistant-retry")
                }
                .themedRows()
            } else if !answers.isEmpty {
                Section {
                    ForEach(answers) { row($0, reason: reason, filled: filled) }
                } header: {
                    GroupTitle("Made by Apple Intelligence. Check before you run it.")
                        .accessibilityIdentifier("assistant-label")
                }
            } else if answered {
                Text("No command came back. Try saying it another way.").themedRows()
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                ActionRow(title: "Ask Apple Intelligence", symbol: "sparkles", id: "assistant-ask", action: ask)
                    .frame(minHeight: 44)
                    .themedRows()
            }
        }
    }

    private func forget() {
        request?.cancel()
        asking = false
        answered = false
        failure = nil
        answers = []
        note = ""
    }

    private func ask() {
        let question = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, commandModel.availability == .available else { return }
        forget()
        asking = true
        // On a phone the keyboard would cover the answers.
        typing = false
        // Only the question, the folder's name, the kind of system and which well-known tools
        // are installed are given to the model.
        let path = session?.controller.workingDirectory
        let folder = RemoteFolder.promptName(path)
        let system = RemoteFolder.systemFamily(path)
        let tools = session.map { Catalogue.bundled.tellingTools(in: $0.controller.context) } ?? []
        let commandModel = commandModel
        request = Task {
            do {
                let found = try await commandModel.answers(
                    to: question, folder: folder, system: system, tools: tools)
                guard !Task.isCancelled else { return }
                // A path the user typed is theirs, not the model's guess.
                let guessable = folder.flatMap { question.contains("/" + $0) ? nil : $0 }
                answers = AssistantFilter.offered(found, folder: guessable, question: question)
                answered = true
            } catch {
                guard !Task.isCancelled else { return }
                failure = "Apple Intelligence couldn't answer that."
            }
            asking = false
        }
    }

    // MARK: Rows

    @ViewBuilder private func section(
        _ title: String, _ items: [OfferedCommand], reason: String?, filled: String?
    ) -> some View {
        if !items.isEmpty {
            Section {
                ForEach(items) { row($0, reason: reason, filled: filled) }
            } header: {
                GroupTitle(title)
            }
        }
    }

    private func row(_ item: OfferedCommand, reason: String?, filled: String?) -> some View {
        let pinned = model.pinned.contains { $0.command == item.command }
        let canUse = reason == nil && item.warning == nil
        // Large text needs the whole width, so the buttons move underneath.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            VStack(alignment: .leading, spacing: 4) {
                Text(item.command).font(.body.monospaced().weight(.semibold))
                if !item.explanation.isEmpty {
                    Text(item.explanation).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
                if let warning = item.warning {
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(Color(theme.danger))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            HStack(spacing: 8) {
                if pinned || PinnedStore.problem(with: item.command) == nil {
                    Button { togglePin(item.command, pinned: pinned) } label: {
                        Image(systemName: pinned ? "pin.fill" : "pin").accentText()
                    }
                    .accessibilityLabel(pinned ? "Unpin" : "Pin")
                    .frame(minWidth: 44, minHeight: 44)
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("assistant-pin-\(item.command)")
                }
                if !canUse {
                    Button("Copy") { copy(item.command) }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("assistant-copy-\(item.command)")
                } else if item.command == filled {
                    Button { use(item.command) } label: { ProminentLabel("Use") }
                        .buttonStyle(.glassProminent)
                        .accessibilityIdentifier("assistant-use-\(item.command)")
                } else {
                    Button("Use") { use(item.command) }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("assistant-use-\(item.command)")
                }
            }
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") { copy(item.command) }
        }
        .themedRows()
    }

    private func use(_ command: String) {
        guard !used else { return }
        // Asked again at the moment of the tap, since output may have arrived.
        guard copyOnlyReason == nil, session?.controller.insert(command) == true else {
            AppPasteboard.string = command
            note = "The command line isn't ready, so it was copied."
            return
        }
        used = true
        window.showingAssistant = false
    }

    private func copy(_ command: String) {
        AppPasteboard.string = command
        note = "Copied."
    }

    private func togglePin(_ command: String, pinned: Bool) {
        note = (pinned ? model.unpin(command) : model.pin(command)) ?? ""
    }
}
