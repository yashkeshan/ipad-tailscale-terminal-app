import TotominalKit
import Observation
import SwiftTerm
import UIKit

/// One pane: a terminal view and its connection. The view lives here, not in the SwiftUI
/// tree, so switching tabs never loses the buffer or stops output.
@MainActor
@Observable
final class PaneSession: Identifiable, TerminalSurface, TerminalViewDelegate {
    nonisolated let id: UUID
    let controller: SessionController
    let title: String
    @ObservationIgnored let view: PaneTerminalView
    @ObservationIgnored private var oscObservation: TerminalOscObservation?

    init(controller: SessionController, title: String) {
        id = controller.id
        self.controller = controller
        self.title = title
        view = PaneTerminalView(frame: CGRect(x: 0, y: 0, width: 640, height: 400))
        view.terminalDelegate = self
        view.inputAccessoryView = nil
        view.accessibilityIdentifier = "terminal"
        controller.surface = self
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

    func connect() {
        controller.connect()
    }

    func focus() {
        _ = view.becomeFirstResponder()
    }

    private func handleOSC(code: Int, payload: [UInt8], screenRow: Int, column: Int) {
        let top = view.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0))?.liveTopRow ?? 0
        controller.handleOSC(code: code, payload: payload, row: top + screenRow, column: column)
    }

    /// The visible text, for accessibility and tests.
    var visibleText: String {
        guard let snapshot = view.terminalContentSnapshot(region: .viewport) else { return "" }
        var lines = snapshot.rows.map(\.text)
        while lines.last?.allSatisfy({ $0 == " " }) == true { lines.removeLast() }
        return lines.joined(separator: "\n")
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
                self?.controller.send(bytes)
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

    func scrolled(source: TerminalView, position: Double) {}

    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}

    func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        // Links come from the server: only web addresses are opened.
        guard let url = URL(string: request.link), BannerLinks.isOpenable(url) else { return }
        UIApplication.shared.open(url)
    }

    func clipboardCopy(source: TerminalView, content: Data) {}

    func clipboardRead(source: TerminalView) -> Data? {
        // Remote programs never read the clipboard.
        nil
    }
}
