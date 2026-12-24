import TotominalKit
import GameController
import Observation
import SwiftTerm
import UIKit

/// Whether the app shows its own list while Command is held. iPadOS 27 showed none for
/// this app. If a later system does, turn this off so two never appear.
enum ShortcutHold {
    static let showsOwnList = true
}

/// One pane: a terminal view and its connection. The view lives here, not in the SwiftUI
/// tree, so switching tabs never loses the buffer or stops output.
@MainActor
@Observable
final class PaneSession: Identifiable, TerminalSurface, TerminalViewDelegate {
    private let _$observationRegistrar = LateNotice()
    nonisolated let id: UUID
    let target: PaneTarget
    let controller: SessionController
    private(set) var title: String
    /// Set while the host wants a password that isn't saved.
    var needsPassword = false
    /// A paste waiting for the user's approval.
    var pendingPaste: String?
    private(set) var controlActive = false
    private(set) var altActive = false
    private(set) var searchSummary = ""
    /// The word the find bar starts with.
    private(set) var searchTerm = ""
    /// True while the app's own list of shortcuts is shown for a held Command key.
    private(set) var showsHeldShortcuts = false
    @ObservationIgnored let view: PaneTerminalView
    @ObservationIgnored private weak var model: AppModel?
    @ObservationIgnored private var oscObservation: TerminalOscObservation?
    /// A password typed for this session. Kept in memory for reconnecting.
    @ObservationIgnored private var passwords = PasswordMemory()
    @ObservationIgnored private var ghostEnabled = true
    @ObservationIgnored private var overlayPending = false
    @ObservationIgnored private var allowsRemoteClipboard = false
    @ObservationIgnored private var scrollback = 0
    @ObservationIgnored private var holdTask: Task<Void, Never>?

    init(pane: Pane, model: AppModel) {
        id = pane.id
        target = pane.target
        self.model = model
        title = model.title(of: pane.target)
        view = PaneTerminalView(
            frame: CGRect(x: 0, y: 0, width: 640, height: 400), font: nil, options: TerminalDefaults.options)
        let historyKey: String
        switch pane.target {
        case .practice: historyKey = "practice"
        case .host(let hostID): historyKey = hostID.uuidString
        }
        controller = SessionController(
            id: pane.id, historyKey: historyKey, history: model.history,
            makeTransport: model.transportFactory(for: pane.target) { [weak model] in
                model?.sessions[pane.id]?.passwords.typed
            })

        view.terminalDelegate = self
        view.inputAccessoryView = nil
        #if DEBUG
        if UITestSupport.hasKeyboardAttached { view.inputView = UIView() }
        #endif
        view.accessibilityIdentifier = "terminal"
        view.onAcceptGhost = { [weak self] in
            guard let self, self.ghostEnabled else { return false }
            guard self.controller.acceptGhost() else { return false }
            PracticeTips.used(SuggestionTip())
            return true
        }
        view.onAcceptGhostWord = { [weak self] in
            guard let self, self.ghostEnabled else { return false }
            guard self.controller.acceptGhostWord() else { return false }
            PracticeTips.used(SuggestionTip())
            return true
        }
        view.onRiskyPaste = { [weak self] text in self?.pendingPaste = text }
        view.onCommandHeld = { [weak self] held in self?.commandKey(held: held) }
        controller.surface = self
        controller.onStateChange = { [weak self] in self?.stateChanged($0) }
        controller.onScreenChange = { [weak self] in self?.screenChanged() }
        controller.onUserInput = { [weak self] in self?.view.showNewest() }
        oscObservation = view.observeOscEvents(codes: [0, 2, 7, 133]) { [weak self] event in
            let code = event.code
            let payload = event.payload
            let row = event.cursor.row
            let column = event.cursor.col
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.handleOSC(code: code, payload: payload, screenRow: row, column: column)
                }
            }
        }
    }

    // MARK: Connection

    func connect() {
        guard !controller.state.isActive else { return }
        if case .host(let hostID) = target, let model, let host = model.host(hostID) {
            title = host.displayName
            if host.auth == .password,
               passwords.needsPrompt(
                hasSaved: model.savedPassword(hostID) != nil,
                savedWasRejected: model.rejectedPasswords.contains(hostID)) {
                needsPassword = true
                return
            }
        }
        needsPassword = false
        view.showNewest()
        controller.connect()
    }

    /// For reopening the app: connects only when that needs nothing from the user.
    func connectIfNothingToAsk() {
        guard case .host(let hostID) = target, model?.canSignInWithoutAsking(hostID) == true else { return }
        connect()
    }

    func connect(password: String, save: Bool) {
        passwords.entered(password, save: save)
        connect()
    }

    private func stateChanged(_ state: SessionState) {
        guard case .host(let hostID) = target, let model, model.host(hostID)?.auth == .password else { return }
        switch state {
        case .connected:
            model.passwordAccepted(hostID)
            if let password = passwords.signedIn() { model.rememberPassword(password, for: hostID) }
        case .disconnected(.authRejected):
            passwords.rejected()
            model.passwordRejected(hostID)
        default:
            break
        }
    }

    func focus() {
        _ = view.becomeFirstResponder()
    }

    // MARK: Appearance

    func apply(_ settings: AppSettings) {
        controller.suggestionsEnabled = settings.ghostTextEnabled || settings.suggestionBarEnabled
        controller.predictsNextCommand = settings.predictsNextCommand
        ghostEnabled = settings.ghostTextEnabled
        allowsRemoteClipboard = settings.allowRemoteClipboard
        view.confirmsRiskyPaste = settings.confirmMultilinePaste
        if scrollback != settings.scrollbackLines {
            scrollback = settings.scrollbackLines
            view.changeScrollback(settings.scrollbackLines)
        }
        updateGhost()
    }

    /// Something on screen moved: output, scrolling or the dimmed text. Many changes in a
    /// row are drawn once, and always after the last of them.
    private func screenChanged() {
        guard !overlayPending else { return }
        overlayPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.overlayPending = false
                #if DEBUG
                if UITestSupport.isActive { TestLog.shared.show(self.visibleText, in: self.id) }
                #endif
                self.updateGhost()
            }
        }
    }

    /// Draws the suggestion at the cursor once the emulator has drawn the cursor itself.
    func updateGhost() {
        view.showGhost(ghostEnabled ? controller.ghost : "", lead: controller.ghostLead)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            MainActor.assumeIsolated { self?.view.positionGhost() }
        }
    }

    private func handleOSC(code: Int, payload: [UInt8], screenRow: Int, column: Int) {
        let top = view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0))?.liveTopRow ?? 0
        controller.handleOSC(code: code, payload: payload, row: top + screenRow, column: column)
    }

    /// The visible text, for tests.
    var visibleText: String {
        guard let snapshot = view.terminalContentSnapshot(region: .viewport) else { return "" }
        // A wrapped row continues the line before it, so narrow screens read the same.
        var lines: [String] = []
        for row in snapshot.rows {
            if row.isWrapped, !lines.isEmpty {
                lines[lines.count - 1] += row.text
            } else {
                lines.append(row.text)
            }
        }
        while lines.last?.allSatisfy({ $0 == " " }) == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    // MARK: Keys

    func press(_ key: SpecialKey) {
        let application = view.terminalInputStateSnapshot()?.applicationCursor ?? false
        var bytes = key.bytes(applicationCursor: application)
        if altActive { bytes.insert(0x1B, at: 0) }
        setModifiers(control: false, alt: false)
        controller.send(bytes)
    }

    /// A printable key from the key row, with Ctrl or Alt applied by the emulator.
    func press(character: String) {
        view.insertText(character)
    }

    func toggleControl() {
        setModifiers(control: !controlActive, alt: altActive)
    }

    func toggleAlt() {
        setModifiers(control: controlActive, alt: !altActive)
    }

    private func setModifiers(control: Bool, alt: Bool) {
        view.controlModifier = control
        view.metaModifier = alt
        controlActive = control
        altActive = alt
    }

    /// Clears the scrollback and asks the shell to redraw.
    func clear() {
        view.clearScrollback()
        view.showNewest()
        controller.send([0x0C])
    }

    func paste(_ text: String) {
        view.pasteText(text)
        pendingPaste = nil
    }

    // MARK: Find

    func find(_ term: String, backwards: Bool) {
        guard !term.isEmpty else {
            endSearch()
            return
        }
        searchTerm = term
        if backwards {
            view.findPrevious(term)
        } else {
            view.findNext(term)
        }
        let summary = view.searchMatchSummary(term)
        searchSummary = summary.total == 0 ? "No matches" : "\(summary.index) of \(summary.total)"
    }

    func useSelectionForFind() {
        let selected = view.getSelection()?.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        if !selected.isEmpty { searchTerm = selected }
    }

    // MARK: Holding Command

    /// Shows the list after Command has been down for a second. It goes away on release,
    /// on any other key, shortcut or touch, and when the terminal loses the focus.
    func commandKey(held: Bool) {
        holdTask?.cancel()
        holdTask = nil
        showHeldList(false)
        guard held, ShortcutHold.showsOwnList else { return }
        var delay = Duration.seconds(1)
        #if DEBUG
        delay = UITestSupport.heldListDelay ?? delay
        #endif
        holdTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.showHeldList(true)
            // The release normally arrives as a press event. The keyboard is also asked,
            // where it reports the key, and the list never stays for good.
            let keyboardSeesCommand = Self.isCommandDown
            for _ in 0..<300 {
                try? await Task.sleep(for: .milliseconds(100))
                if Task.isCancelled || (keyboardSeesCommand && !Self.isCommandDown) { break }
            }
            if !Task.isCancelled { self?.showHeldList(false) }
        }
    }

    private func showHeldList(_ shown: Bool) {
        guard showsHeldShortcuts != shown else { return }
        showsHeldShortcuts = shown
        #if DEBUG
        TestLog.shared.heldList(shown: shown)
        #endif
    }

    private static var isCommandDown: Bool {
        guard let keys = GCKeyboard.coalesced?.keyboardInput else { return false }
        return [GCKeyCode.leftGUI, .rightGUI].contains { keys.button(forKeyCode: $0)?.isPressed == true }
    }

    func findAgain(backwards: Bool) {
        find(searchTerm, backwards: backwards)
    }

    func endSearch() {
        view.clearSearch()
        searchSummary = ""
    }

    // MARK: TerminalSurface

    var size: TerminalSize {
        let dimensions = view.terminalDimensions
        let scale = view.traitCollection.displayScale
        return TerminalSize(
            cols: dimensions.cols, rows: dimensions.rows,
            pixelWidth: Int(view.bounds.width * scale), pixelHeight: Int(view.bounds.height * scale))
    }

    func feed(_ bytes: [UInt8]) {
        view.feed(byteArray: bytes[...])
        view.leaveErasedHistory()
    }

    func screenState(rows: Range<Int>?) -> ScreenState? {
        let region: TerminalContentRegion = rows.map { .rows($0) } ?? .history(maximumScrollbackRows: 0)
        return view.terminalContentSnapshot(region: region).map(ScreenState.init)
    }

    // MARK: TerminalViewDelegate

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        let bytes = Array(data)
        // SwiftTerm may call this while it holds its lock, so act on the next turn.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Ctrl and Alt apply to one key.
                self.controlActive = self.view.controlModifier
                self.altActive = self.view.metaModifier
                self.controller.send(bytes)
            }
        }
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.controller.resize(self.size)
            }
        }
    }

    func setTerminalTitle(source: TerminalView, title: String) {}

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func scrolled(source: TerminalView, position: Double) {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.screenChanged() }
        }
    }

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        // Links come from the server: only web addresses are opened.
        guard let url = URL(string: request.link), BannerLinks.isOpenable(url) else { return }
        UIApplication.shared.open(url)
    }

    func clipboardCopy(source: TerminalView, content: Data) {
        guard allowsRemoteClipboard, let text = String(data: content, encoding: .utf8) else { return }
        AppPasteboard.string = text
    }

    func clipboardRead(source: TerminalView) -> Data? {
        // Remote programs never read the clipboard.
        nil
    }
}
