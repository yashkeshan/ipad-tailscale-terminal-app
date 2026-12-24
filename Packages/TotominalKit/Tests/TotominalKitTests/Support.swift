import Foundation
import SwiftTerm
import Testing
@testable import TotominalKit

/// The emulator asks its host for very little when there is no display.
final class SilentDelegate: TerminalDelegate {
    func send(source: Terminal, data: ArraySlice<UInt8>) {}
}

/// A real SwiftTerm emulator without a display. `HeadlessTerminal` is not built for iOS,
/// so this wraps `Terminal` directly and the same tests run in the simulator.
@MainActor
final class HeadlessSurface: TerminalSurface {
    let terminal: Terminal
    private let delegate = SilentDelegate()
    private(set) var size: TerminalSize
    weak var controller: SessionController?
    private var observation: TerminalOscObservation?

    init(cols: Int = 80, rows: Int = 24) {
        size = TerminalSize(cols: cols, rows: rows)
        terminal = Terminal(delegate: delegate, options: TerminalOptions(cols: cols, rows: rows, scrollback: 500))
        observation = terminal.observeOscEvents(codes: [0, 2, 7, 133]) { [weak self] event in
            Task { @MainActor in
                guard let self else { return }
                let top = self.terminal.contentSnapshot(region: .history(maximumScrollbackRows: 0)).liveTopRow
                self.controller?.handleOSC(
                    code: event.code, payload: event.payload, row: top + event.cursor.row, column: event.cursor.col)
            }
        }
    }

    func feed(_ bytes: [UInt8]) {
        terminal.terminalLock.withLock { terminal.feed(buffer: bytes[...]) }
    }

    func resize(columns: Int) {
        terminal.terminalLock.withLock { terminal.resize(cols: columns, rows: size.rows) }
        size = TerminalSize(cols: columns, rows: size.rows)
    }

    /// The text without the breaks between rows.
    var joined: String {
        terminal.contentSnapshot(region: .all).rows.map(\.text).joined()
    }

    func feed(_ text: String) {
        feed(Array(text.utf8))
    }

    func screenState(rows: Range<Int>?) -> ScreenState? {
        ScreenState(terminal.contentSnapshot(region: rows.map { .rows($0) } ?? .history(maximumScrollbackRows: 0)))
    }

    var screen: ScreenState { screenState(rows: nil)! }

    /// Everything in the buffer, including scrollback, with trailing spaces removed.
    var text: String {
        terminal.contentSnapshot(region: .all).rows.map { row in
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
