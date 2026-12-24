import Foundation
import Observation

/// The emulator as the session sees it. The app implements this with a terminal view,
/// tests with a headless terminal.
@MainActor
public protocol TerminalSurface: AnyObject {
    var size: TerminalSize { get }
    func feed(_ bytes: [UInt8])
    /// The live screen, or the given scroll-invariant rows.
    func screenState(rows: Range<Int>?) -> ScreenState?
}

/// One pane's connection: its state, its command line and its suggestions.
@MainActor
@Observable
public final class SessionController: Identifiable {
    private let _$observationRegistrar = LateNotice()
    public typealias TransportFactory = @MainActor (_ decideHostKey: @escaping HostKeyDecider) throws -> any TerminalTransport

    public nonisolated let id: UUID
    public private(set) var state: SessionState = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    @ObservationIgnored public var onStateChange: (@MainActor (SessionState) -> Void)?
    public private(set) var completions: Completions = .empty
    /// Dimmed text to draw at the cursor.
    public private(set) var ghost = "" {
        didSet { onScreenChange?() }
    }
    /// Cells between the cursor and where the dimmed text goes, while typed characters
    /// that it was trimmed by are still waiting for their echo.
    public private(set) var ghostLead = 0 {
        didSet { onScreenChange?() }
    }
    /// The shell's folder, when it says.
    public private(set) var workingDirectory: String?
    /// The window title set by the program running in the terminal.
    public private(set) var terminalTitle = ""
    public private(set) var bannerText = ""
    public private(set) var bannerLinks: [URL] = []
    public private(set) var hostKeyPrompt: HostKeyPrompt?
    /// Increases after every chunk of output, for views that draw on top of the terminal.
    public private(set) var outputRevision = 0 {
        didSet { onScreenChange?() }
    }
    /// Called after output and after the dimmed text changes. A view's `onChange` isn't enough
    /// for this: SwiftUI skips it when the value changes again within one frame.
    @ObservationIgnored public var onScreenChange: (@MainActor () -> Void)?
    /// Called when the user sends anything, however it was entered, but not for the emulator's
    /// own answers. A view that was scrolled back returns to the prompt then.
    @ObservationIgnored public var onUserInput: (@MainActor () -> Void)?

    public var suggestionsEnabled = true {
        didSet { refresh() }
    }
    /// Offer a next command on an empty line.
    public var predictsNextCommand = true {
        didSet { refresh() }
    }

    @ObservationIgnored public weak var surface: (any TerminalSurface)?

    @ObservationIgnored private let historyKey: String
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let engine: CompletionEngine
    @ObservationIgnored private let makeTransport: TransportFactory
    @ObservationIgnored private var transport: (any TerminalTransport)?
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var tracker = LineTracker()
    @ObservationIgnored private var cwd = CwdTracker()
    /// What lookups found on this computer.
    public private(set) var context = RemoteContext()
    @ObservationIgnored private var probing: ReadOnlyProbe?
    @ObservationIgnored private var probedCommandNames = false
    @ObservationIgnored private var awaitingEcho = false
    @ObservationIgnored private var completionLine = ""
    /// Lines the screen may show while typed characters are on their way, oldest first.
    @ObservationIgnored private var unechoed: [String] = []
    @ObservationIgnored private var echoTask: Task<Void, Never>?
    /// The last command line run in this connection, and what a line being run follows.
    @ObservationIgnored private var lastCommand: String?
    @ObservationIgnored private var runningAfter: String?
    @ObservationIgnored private var runningIn: String?
    @ObservationIgnored private var hostKeyContinuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var pendingSize: TerminalSize?
    @ObservationIgnored private var sentSize: TerminalSize?
    @ObservationIgnored private var resizeTask: Task<Void, Never>?
    @ObservationIgnored private var hasConnected = false

    /// How long typed characters may go without an echo before nothing is shown: a
    /// password prompt echoes nothing.
    static let echoWait = Duration.milliseconds(400)

    public init(
        id: UUID = UUID(), historyKey: String, history: HistoryStore,
        engine: CompletionEngine = CompletionEngine(), makeTransport: @escaping TransportFactory
    ) {
        self.id = id
        self.historyKey = historyKey
        self.history = history
        self.engine = engine
        self.makeTransport = makeTransport
    }

    // MARK: Connection

    public func connect() {
        guard !state.isActive else { return }
        tearDown()
        generation += 1
        let generation = generation
        tracker.reset()
        cwd.reset()
        context = RemoteContext()
        probedCommandNames = false
        probing = nil
        awaitingEcho = false
        lastCommand = nil
        runningAfter = nil
        runningIn = nil
        workingDirectory = nil
        bannerText = ""
        bannerLinks = []
        clearSuggestions()
        if hasConnected, let surface {
            // Leave any full screen program and its modes, keeping the scrollback. Leaving the
            // alternate screen also restores the cursor, so only do that when it is active.
            if surface.screenState(rows: nil)?.isAlternate == true { surface.feed(Array("\u{1b}[?1049l".utf8)) }
            surface.feed(Array("\u{1b}[?1000l\u{1b}[?1002l\u{1b}[?1003l\u{1b}[?1006l\u{1b}[?2004l\u{1b}[?1l\u{1b}>\u{1b}[?25h\u{1b}[0m\r\n".utf8))
        }
        state = .connecting

        let transport: any TerminalTransport
        do {
            transport = try makeTransport { [weak self] prompt in
                await self?.askHostKey(prompt) ?? false
            }
        } catch {
            state = .disconnected(error as? DisconnectReason ?? .failed("Could not prepare the connection."))
            return
        }
        self.transport = transport
        let size = surface?.size ?? .standard
        sentSize = size

        tasks.append(Task { [weak self] in
            for await event in transport.events {
                guard let self, self.generation == generation else { break }
                self.handle(event)
            }
        })
        tasks.append(Task { [weak self] in
            do {
                try await transport.start(size: size)
            } catch {
                guard let self, self.generation == generation else { return }
                self.fail(error as? DisconnectReason ?? .failed("Could not connect."))
            }
        })
    }

    public func disconnect() {
        guard state != .idle else { return }
        let wasActive = state.isActive
        generation += 1
        tearDown()
        if wasActive { state = .disconnected(.closedByUser) }
    }

    private func tearDown() {
        answerHostKey(false)
        resizeTask?.cancel()
        resizeTask = nil
        pendingSize = nil
        for task in tasks { task.cancel() }
        tasks = []
        if let transport {
            self.transport = nil
            Task { await transport.close() }
        }
        clearSuggestions()
    }

    private func fail(_ reason: DisconnectReason) {
        if case .disconnected = state { return }
        answerHostKey(false)
        state = .disconnected(reason)
        clearSuggestions()
    }

    private func handle(_ event: TransportEvent) {
        switch event {
        case .state(let next):
            switch next {
            case .disconnected(let reason):
                fail(reason)
            case .connected:
                hasConnected = true
                state = next
                // The size may have changed while connecting.
                if let size = surface?.size, size != sentSize { resize(size) }
            default:
                if case .disconnected = state { return }
                state = next
            }
        case .banner(let text):
            let clean = BannerLinks.displayText(text)
            guard !clean.isEmpty, bannerText.count < 4000 else { return }
            bannerText += bannerText.isEmpty ? clean : "\n" + clean
            bannerLinks = BannerLinks.find(in: bannerText)
            if case .disconnected = state { return }
            if state != .connected { state = .authenticating(banner: bannerText) }
        case .output(let bytes):
            receive(bytes)
        case .exit(let status):
            fail(.exited(status: status))
        }
    }

    private func receive(_ bytes: [UInt8]) {
        guard let surface else { return }
        surface.feed(bytes)
        awaitingEcho = false
        if let screen = surface.screenState(rows: nil) {
            let extra = tracker.rowsNeeded.flatMap { surface.screenState(rows: $0) }
            if let command = tracker.update(screen: screen, resolving: extra) {
                lastCommand = history.record(command, host: historyKey, directory: runningIn, after: runningAfter)
                // It may have brought new commands, which are looked up when next needed.
                if Self.installs(command) { probedCommandNames = false }
            }
        }
        outputRevision &+= 1
        refresh()
    }

    // MARK: Input

    /// Sends typed or pasted bytes to the shell.
    public func send(_ bytes: [UInt8]) {
        guard state == .connected, let transport, !bytes.isEmpty else { return }
        // Nothing on the line changes, so nothing shown should either.
        if LineTracker.isEmulatorReply(bytes) {
            transport.write(bytes)
            return
        }
        onUserInput?()
        // What the screen should come to show, worked out before anything changes.
        let next = lineAfterTyping(bytes)
        if let screen = surface?.screenState(rows: nil), tracker.userSent(bytes, screen: screen) {
            // Kept until the line can be read back from the screen.
            runningAfter = lastCommand
            runningIn = workingDirectory
            lastCommand = nil
        }
        if bytes.contains(0x0D) || bytes.contains(0x0A) {
            // The command may change files or branches.
            context.listings = [:]
            context.branches = [:]
        }
        awaitingEcho = true
        if let next {
            keepSuggestions(expecting: next)
        } else {
            clearSuggestions()
        }
        transport.write(bytes)
    }

    /// Whether a line may have installed something: `npm install`, `brew upgrade`, a script.
    nonisolated static func installs(_ command: String) -> Bool {
        let installers: Set<String> = [
            "apt", "apt-get", "brew", "bun", "cargo", "conda", "dnf", "gem", "go", "mamba", "npm", "pacman", "pip",
            "pip3", "pipx", "pnpm", "snap", "uv", "yarn", "zypper",
        ]
        let verbs: Set<String> = ["install", "i", "add", "upgrade", "tool", "global", "-S", "-Syu"]
        return CommandLexer.commands(in: command).contains { segment in
            let words = segment.first == "sudo" ? Array(segment.dropFirst()) : segment
            guard let name = words.first else { return false }
            if name == "sh" || name == "bash" { return true }
            return words.contains("install") || (installers.contains(name) && !verbs.isDisjoint(with: words.dropFirst()))
        }
    }

    /// The line as it will be once these bytes are echoed, when that can be told: plain
    /// text or one Backspace while suggestions are showing.
    private func lineAfterTyping(_ bytes: [UInt8]) -> String? {
        guard !ghost.isEmpty || !completions.suggestions.isEmpty else { return nil }
        let line = unechoed.last ?? completionLine
        if bytes == [0x7F] {
            return line.isEmpty ? nil : String(line.dropLast())
        }
        guard let text = String(bytes: bytes, encoding: .utf8), ShellText.isSafeCandidate(text) else { return nil }
        return line + text
    }

    /// Keeps the bar still until the echo arrives, and trims the dimmed text by what was
    /// typed into it. Accepting waits for the echo.
    private func keepSuggestions(expecting next: String) {
        let line = unechoed.last ?? completionLine
        let typed = next.hasPrefix(line) ? String(next.dropFirst(line.count)) : ""
        if !typed.isEmpty, ghost.unicodeScalars.starts(with: typed.unicodeScalars) {
            ghost = String(ghost.unicodeScalars.dropFirst(typed.unicodeScalars.count))
            ghostLead += typed.count
        } else {
            ghost = ""
            ghostLead = 0
        }
        if unechoed.isEmpty {
            unechoed = [completionLine]
            waitForEcho()
        }
        unechoed.append(next)
    }

    private func waitForEcho() {
        echoTask?.cancel()
        echoTask = Task { [weak self] in
            try? await Task.sleep(for: Self.echoWait)
            guard !Task.isCancelled else { return }
            self?.clearSuggestions()
        }
    }

    public func resize(_ size: TerminalSize) {
        pendingSize = size
        guard resizeTask == nil, transport != nil else { return }
        resizeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self, !Task.isCancelled else { return }
            self.resizeTask = nil
            guard let size = self.pendingSize, size != self.sentSize else { return }
            self.sentSize = size
            self.transport?.resize(size)
        }
    }

    // MARK: Terminal reports

    /// An OSC sequence the emulator saw. Rows are scroll-invariant.
    public func handleOSC(code: Int, payload: [UInt8], row: Int, column: Int) {
        let text = String(decoding: payload.prefix(4096), as: UTF8.self)
        switch code {
        case 0, 2:
            terminalTitle = String(String.UnicodeScalarView(text.unicodeScalars.filter { !ShellText.isUnsafeScalar($0) }).prefix(200))
            cwd.report(title: text)
        case 7: cwd.report(url: text)
        case 133:
            if text.hasPrefix("B") {
                tracker.promptMarked(row: row, column: column)
                if let screen = surface?.screenState(rows: nil) { tracker.checkPrompt(screen: screen) }
            }
        default: return
        }
        if context.workingDirectory != cwd.directory {
            context.workingDirectory = cwd.directory
            workingDirectory = cwd.directory
            refresh()
        } else if code == 133 {
            refresh()
        }
    }

    // MARK: Host key

    private func askHostKey(_ prompt: HostKeyPrompt) async -> Bool {
        answerHostKey(false)
        return await withCheckedContinuation { continuation in
            hostKeyContinuation = continuation
            hostKeyPrompt = prompt
            state = .verifyingHost
        }
    }

    public func answerHostKey(_ trust: Bool) {
        hostKeyPrompt = nil
        hostKeyContinuation?.resume(returning: trust)
        hostKeyContinuation = nil
    }

    // MARK: The prompt

    /// Whether closing would end something: a full screen program, or a line that was sent
    /// with no prompt back yet. When it can't be told, the answer is yes.
    public var isBusy: Bool {
        // Read so that views update as output arrives.
        _ = outputRevision
        guard state == .connected else { return false }
        guard let screen = surface?.screenState(rows: nil) else { return true }
        return screen.isAlternate || tracker.awaitingPrompt
    }

    /// Connected and at a known empty prompt.
    public var canInsert: Bool {
        _ = outputRevision
        guard state == .connected, !awaitingEcho, let screen = surface?.screenState(rows: nil) else { return false }
        return tracker.isAtEmptyPrompt(screen: screen)
    }

    /// The text typed at the prompt, "" at an empty one, or nil when it isn't known.
    public var currentText: String? {
        if canInsert { return "" }
        return currentLine()?.text
    }

    /// Puts a command on the empty command line. Return is never sent.
    @discardableResult
    public func insert(_ command: String) -> Bool {
        guard canInsert, command.count <= HistoryStore.maximumCommandLength, ShellText.isSafeCandidate(command),
              !DestructiveClassifier.isDestructive(command) else { return false }
        send(Array(command.utf8))
        return true
    }

    // MARK: Suggestions

    private func clearSuggestions() {
        completionLine = ""
        forgetEcho()
        if completions != .empty { completions = .empty }
        if !ghost.isEmpty { ghost = "" }
    }

    private func forgetEcho() {
        echoTask?.cancel()
        echoTask = nil
        unechoed = []
        if ghostLead != 0 { ghostLead = 0 }
    }

    private func currentLine() -> TrackedLine? {
        guard state == .connected, !awaitingEcho, let screen = surface?.screenState(rows: nil) else { return nil }
        return tracker.current(screen: screen)
    }

    /// True while the screen is on its way to what was typed, so nothing should change.
    private func isStillEchoing() -> Bool {
        guard !unechoed.isEmpty, let screen = surface?.screenState(rows: nil) else { return false }
        let shown = tracker.shown(screen: screen)
        guard let index = unechoed.firstIndex(where: shown.contains) else { return false }
        if index == unechoed.count - 1 { return false }
        if index > 0 {
            unechoed.removeFirst(index)
            waitForEcho()
        }
        ghostLead = ghost.isEmpty ? 0 : max(0, unechoed[unechoed.count - 1].count - unechoed[0].count)
        return true
    }

    private func refresh() {
        guard suggestionsEnabled, state == .connected else {
            clearSuggestions()
            return
        }
        if isStillEchoing() { return }
        forgetEcho()
        guard !awaitingEcho, let screen = surface?.screenState(rows: nil) else {
            clearSuggestions()
            return
        }
        let line: String
        let result: Completions
        if let typed = tracker.current(screen: screen), !typed.text.isEmpty {
            guard typed.isAtEnd else {
                clearSuggestions()
                return
            }
            line = typed.text
            result = engine.complete(
                line: line, history: history.entries(host: historyKey), context: context, previous: lastCommand,
                blocked: history.blocked(host: historyKey))
        } else if predictsNextCommand, let lastCommand, tracker.isAtEmptyPrompt(screen: screen) {
            line = ""
            result = engine.predict(
                after: lastCommand, history: history.entries(host: historyKey), context: context,
                blocked: history.blocked(host: historyKey))
        } else {
            clearSuggestions()
            return
        }
        completionLine = line
        if result != completions { completions = result }
        if result.ghost != ghost { ghost = result.ghost }
        if let need = result.needs.first {
            run(need)
        } else if !probedCommandNames, !context.commandNames.isEmpty {
            // Something was installed since. The old list serves until the new one is here.
            run(.commandNames)
        }
    }

    /// Finds out which commands the computer has, for the assistant.
    public func lookUpCommands() {
        guard state == .connected else { return }
        run(.commandNames)
    }

    private func run(_ probe: ReadOnlyProbe) {
        guard probing == nil, let transport else { return }
        if probe == .commandNames, probedCommandNames { return }
        probing = probe
        let generation = generation
        tasks.append(Task { [weak self] in
            let result = try? await transport.probe(probe)
            guard let self, self.generation == generation else { return }
            self.probing = nil
            let lines = result?.lines ?? []
            // A failure is cached too, so it isn't retried on every keystroke.
            switch probe {
            case .commandNames:
                self.probedCommandNames = true
                // A list that couldn't be fetched again leaves the old one in place.
                if !lines.isEmpty { self.context.commandNames = lines }
            case .listDirectory(let path):
                self.context.listings[path] = lines
            case .gitBranches(let directory):
                self.context.branches[directory] = lines
            }
            self.refresh()
        })
    }

    /// Accepts the dimmed text. Returns false when there is none, so the key goes to the shell.
    @discardableResult
    public func acceptGhost() -> Bool {
        guard !ghost.isEmpty, let first = completions.suggestions.first else { return false }
        return accept(first)
    }

    /// Accepts the dimmed text up to the end of its next word.
    @discardableResult
    public func acceptGhostWord() -> Bool {
        guard !ghost.isEmpty, isConfirmed() else { return false }
        let word = Self.firstWord(of: ghost)
        guard ShellText.isSafeCandidate(word) else { return false }
        send(Array(word.utf8))
        return true
    }

    /// Leading spaces and the next word, ending before a space or after a "/".
    static func firstWord(of text: String) -> String {
        var word = ""
        var started = false
        var escaped = false
        for character in text {
            if character == " ", !escaped, started { break }
            word.append(character)
            if character != " " { started = true }
            if character == "/", !escaped { break }
            escaped = character == "\\" && !escaped
        }
        return word
    }

    /// The screen still shows the line the suggestions were made for.
    private func isConfirmed() -> Bool {
        guard unechoed.isEmpty else { return false }
        if completionLine.isEmpty { return canInsert }
        guard let line = currentLine(), line.isAtEnd else { return false }
        return line.text == completionLine
    }

    /// Types a suggestion. Return is never sent.
    @discardableResult
    public func accept(_ suggestion: Suggestion) -> Bool {
        // The screen may have moved on since the suggestion was drawn.
        guard completions.suggestions.contains(suggestion), isConfirmed() else { return false }
        let bytes = suggestion.keystrokes
        guard !bytes.isEmpty, !bytes.contains(0x0D), !bytes.contains(0x0A) else { return false }
        send(bytes)
        return true
    }

    /// "Don't suggest this": forgets a history line and never offers it again.
    public func block(_ suggestion: Suggestion) {
        history.block(suggestion.resultingLine, host: historyKey)
        refresh()
    }
}
