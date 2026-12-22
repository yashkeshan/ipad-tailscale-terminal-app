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
    public typealias TransportFactory = @MainActor (_ decideHostKey: @escaping HostKeyDecider) throws -> any TerminalTransport

    public nonisolated let id: UUID
    public private(set) var state: SessionState = .idle {
        didSet { if state != oldValue { onStateChange?(state) } }
    }
    @ObservationIgnored public var onStateChange: (@MainActor (SessionState) -> Void)?
    public private(set) var completions: Completions = .empty
    /// Dimmed text to draw at the cursor.
    public private(set) var ghost = ""
    /// The window title set by the program running in the terminal.
    public private(set) var terminalTitle = ""
    public private(set) var bannerText = ""
    public private(set) var bannerLinks: [URL] = []
    public private(set) var hostKeyPrompt: HostKeyPrompt?
    /// Increases after every chunk of output, for views that draw on top of the terminal.
    public private(set) var outputRevision = 0

    public var suggestionsEnabled = true {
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
    @ObservationIgnored private var context = RemoteContext()
    @ObservationIgnored private var probing: ReadOnlyProbe?
    @ObservationIgnored private var probedCommandNames = false
    @ObservationIgnored private var awaitingEcho = false
    @ObservationIgnored private var completionLine = ""
    @ObservationIgnored private var hostKeyContinuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored private var pendingSize: TerminalSize?
    @ObservationIgnored private var sentSize: TerminalSize?
    @ObservationIgnored private var resizeTask: Task<Void, Never>?
    @ObservationIgnored private var hasConnected = false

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
                history.record(command, host: historyKey)
            }
        }
        outputRevision &+= 1
        refresh()
    }

    // MARK: Input

    /// Sends typed or pasted bytes to the shell.
    public func send(_ bytes: [UInt8]) {
        guard state == .connected, let transport, !bytes.isEmpty else { return }
        if let screen = surface?.screenState(rows: nil) {
            tracker.userSent(bytes, screen: screen)
        }
        if bytes.contains(0x0D) || bytes.contains(0x0A) {
            // The command may change files or branches.
            context.listings = [:]
            context.branches = [:]
        }
        awaitingEcho = true
        clearSuggestions()
        transport.write(bytes)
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
            if text.hasPrefix("B") { tracker.promptMarked(row: row, column: column) }
        default: return
        }
        if context.workingDirectory != cwd.directory {
            context.workingDirectory = cwd.directory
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

    // MARK: Suggestions

    private func clearSuggestions() {
        completionLine = ""
        if completions != .empty { completions = .empty }
        if !ghost.isEmpty { ghost = "" }
    }

    private func currentLine() -> TrackedLine? {
        guard state == .connected, !awaitingEcho, let screen = surface?.screenState(rows: nil) else { return nil }
        return tracker.current(screen: screen)
    }

    private func refresh() {
        guard suggestionsEnabled, let line = currentLine(), line.isAtEnd else {
            clearSuggestions()
            return
        }
        let result = engine.complete(line: line.text, history: history.entries(host: historyKey), context: context)
        completionLine = line.text
        if result != completions { completions = result }
        if result.ghost != ghost { ghost = result.ghost }
        if let need = result.needs.first { run(need) }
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
                self.context.commandNames = lines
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

    /// Types a suggestion. Return is never sent.
    @discardableResult
    public func accept(_ suggestion: Suggestion) -> Bool {
        // The screen may have moved on since the suggestion was drawn.
        guard completions.suggestions.contains(suggestion), let line = currentLine(), line.isAtEnd,
              line.text == completionLine else { return false }
        let bytes = suggestion.keystrokes
        guard !bytes.isEmpty, !bytes.contains(0x0D), !bytes.contains(0x0A) else { return false }
        send(bytes)
        return true
    }
}
