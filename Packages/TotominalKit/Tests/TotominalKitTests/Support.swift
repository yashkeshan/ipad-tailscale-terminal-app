import Foundation
import SwiftTerm
import Testing
@testable import TotominalKit

/// A real SwiftTerm emulator without a display.
@MainActor
final class HeadlessSurface: TerminalSurface {
    let terminal: HeadlessTerminal
    private(set) var size: TerminalSize
    weak var controller: SessionController?
    private var observation: TerminalOscObservation?

    init(cols: Int = 80, rows: Int = 24) {
        size = TerminalSize(cols: cols, rows: rows)
        terminal = HeadlessTerminal(options: TerminalOptions(cols: cols, rows: rows, scrollback: 500)) { _ in }
        observation = terminal.terminal.observeOscEvents(codes: [0, 2, 7, 133]) { [weak self] event in
            Task { @MainActor in
                guard let self else { return }
                let top = self.terminal.terminalContentSnapshot(region: .history(maximumScrollbackRows: 0)).liveTopRow
                self.controller?.handleOSC(
                    code: event.code, payload: event.payload, row: top + event.cursor.row, column: event.cursor.col)
            }
        }
    }

    func feed(_ bytes: [UInt8]) {
        terminal.dataReceived(slice: bytes[...])
    }

    func feed(_ text: String) {
        feed(Array(text.utf8))
    }

    func screenState(rows: Range<Int>?) -> ScreenState? {
        ScreenState(terminal.terminalContentSnapshot(region: rows.map { .rows($0) } ?? .history(maximumScrollbackRows: 0)))
    }

    var screen: ScreenState { screenState(rows: nil)! }

    /// Everything in the buffer, including scrollback, with trailing spaces removed.
    var text: String {
        terminal.terminalContentSnapshot(region: .all).rows.map { row in
            var line = row.text
            while line.last == " " { line.removeLast() }
            return line
        }.joined(separator: "\n")
    }
}

@MainActor
func eventually(
    _ what: String = "condition", timeout: Duration = .seconds(5), _ condition: () -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) async {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        if ContinuousClock.now > deadline {
            Issue.record("timed out waiting for \(what)", sourceLocation: sourceLocation)
            return
        }
        try? await Task.sleep(for: .milliseconds(5))
    }
}
