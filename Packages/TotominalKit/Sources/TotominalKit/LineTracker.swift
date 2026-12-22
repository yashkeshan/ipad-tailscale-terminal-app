import Foundation
import SwiftTerm

/// A copied terminal row.
public struct ScreenRow: Equatable, Sendable {
    public struct Cell: Equatable, Sendable {
        public var text: String
        public var width: Int

        public init(text: String, width: Int) {
            self.text = text
            self.width = width
        }

        var isBlank: Bool { text.isEmpty || text == "\u{0}" || text == " " }
    }

    public var number: Int
    public var isWrapped: Bool
    public var cells: [Cell]

    public init(number: Int, isWrapped: Bool, cells: [Cell]) {
        self.number = number
        self.isWrapped = isWrapped
        self.cells = cells
    }

    /// Text of the cells in a column range, skipping the second half of wide characters.
    func text(from: Int, to: Int) -> String {
        var out = ""
        for column in max(0, from)..<max(max(0, from), min(to, cells.count)) {
            let cell = cells[column]
            if cell.width == 0 { continue }
            out += cell.isBlank ? " " : cell.text
        }
        return out
    }
}

/// The part of the emulator screen the tracker looks at.
public struct ScreenState: Equatable, Sendable {
    public var rows: [ScreenRow]
    public var cursorRow: Int
    public var cursorColumn: Int
    public var isAlternate: Bool

    public init(rows: [ScreenRow], cursorRow: Int, cursorColumn: Int, isAlternate: Bool) {
        self.rows = rows
        self.cursorRow = cursorRow
        self.cursorColumn = cursorColumn
        self.isAlternate = isAlternate
    }

    public init(_ snapshot: TerminalContentSnapshot) {
        self.init(
            rows: snapshot.rows.map { row in
                ScreenRow(
                    number: row.absoluteRow, isWrapped: row.isWrapped,
                    cells: row.cells.map { ScreenRow.Cell(text: $0.text, width: $0.width) })
            },
            cursorRow: snapshot.cursorRow, cursorColumn: snapshot.cursorColumn,
            isAlternate: snapshot.inputState.isAlternateBuffer)
    }

    func row(_ number: Int) -> ScreenRow? {
        rows.first { $0.number == number }
    }
}

/// The command line as currently shown after the prompt.
public struct TrackedLine: Equatable, Sendable {
    /// Text from the prompt to the cursor.
    public var text: String
    /// False when there is text after the cursor, so nothing can be appended.
    public var isAtEnd: Bool
}

/// Follows the command line by reading the screen, so history recall, reverse search and
/// the shell's own completion stay correct. Keystrokes are only used to notice whether
/// what was typed is echoed: unechoed input (a password) is never reported or saved.
public struct LineTracker: Sendable {
    private struct Anchor: Sendable {
        var row: Int
        var column: Int
        var prompt: String
        /// The shell itself said a command line starts here.
        var marked: Bool
    }

    private struct Pending: Sendable {
        var anchor: Anchor
        var typed: String
        var edited: Bool
        var confirmed: Bool
        var lineAtEnter: String?
        /// The cursor row when Return was sent.
        var row: Int
    }

    private var anchor: Anchor?
    private var typed = ""
    private var edited = false
    private var confirmed = false
    private var skipUntilReturn = false
    private var pending: Pending?
    private var mark: (row: Int, column: Int)?

    public init() {}

    /// Forgets everything, for a new connection.
    public mutating func reset() {
        self = LineTracker()
    }

    /// The shell says a command line starts here (OSC 133 `B`).
    public mutating func promptMarked(row: Int, column: Int) {
        mark = (row, column)
    }

    /// Rows needed to finish a line that was submitted, if one is waiting.
    public var rowsNeeded: Range<Int>? {
        pending.map { $0.anchor.row..<($0.anchor.row + 24) }
    }

    // MARK: Input

    private enum Input {
        case character(Unicode.Scalar)
        case backspace
        case submit
        case interrupt
        case clearLine
        case edit
    }

    private static func parse(_ bytes: [UInt8]) -> [Input] {
        var inputs: [Input] = []
        let scalars = Array(String(decoding: bytes, as: UTF8.self).unicodeScalars)
        var i = 0
        var pasting = false
        while i < scalars.count {
            let s = scalars[i]
            if s == "\u{1B}" {
                let start = i
                i += 1
                guard i < scalars.count else {
                    inputs.append(.edit)
                    break
                }
                let kind = scalars[i]
                if kind == "[" {
                    i += 1
                    var parameters = ""
                    while i < scalars.count, !(0x40...0x7E).contains(scalars[i].value) {
                        parameters.unicodeScalars.append(scalars[i])
                        i += 1
                    }
                    guard i < scalars.count else { break }
                    let final = scalars[i]
                    i += 1
                    if final == "~", parameters == "200" { pasting = true; continue }
                    if final == "~", parameters == "201" { pasting = false; continue }
                    // Arrows, Home, End, Delete and paging edit the line. Everything else
                    // (device reports, focus and mouse events) is the emulator talking.
                    if "ABCDHF~".unicodeScalars.contains(final), !parameters.hasPrefix("<"), !parameters.hasPrefix("?") {
                        inputs.append(.edit)
                    }
                } else if kind == "O" {
                    i += 2
                    inputs.append(.edit)
                } else if kind == "]" || kind == "P" || kind == "_" || kind == "^" {
                    // String replies from the emulator end with BEL or ST.
                    while i < scalars.count, scalars[i] != "\u{7}", scalars[i] != "\u{1B}" { i += 1 }
                    if i < scalars.count, scalars[i] == "\u{1B}" { i += 2 } else { i += 1 }
                } else {
                    i = start + 2
                    inputs.append(.edit)
                }
                continue
            }
            i += 1
            switch s.value {
            case 0x0D, 0x0A: inputs.append(pasting ? .edit : .submit)
            case 0x03: inputs.append(.interrupt)
            case 0x7F, 0x08: inputs.append(.backspace)
            case 0x15: inputs.append(.clearLine)
            case 0x00..<0x20: inputs.append(.edit)
            default: inputs.append(.character(s))
            }
        }
        return inputs
    }

    /// Call with every byte sent to the shell, together with the screen as it is now,
    /// before any echo can arrive.
    public mutating func userSent(_ bytes: [UInt8], screen: ScreenState) {
        for input in Self.parse(bytes) {
            switch input {
            case .submit:
                submit(screen: screen)
            case .interrupt:
                clearLine()
                skipUntilReturn = false
                pending = nil
            case .character(let scalar):
                begin(screen: screen)
                if anchor != nil { typed.unicodeScalars.append(scalar) }
            case .backspace:
                begin(screen: screen)
                if !typed.unicodeScalars.isEmpty { typed.unicodeScalars.removeLast() } else { edited = true }
            case .clearLine:
                begin(screen: screen)
                typed = ""
                edited = true
            case .edit:
                begin(screen: screen)
                edited = true
            }
        }
    }

    private mutating func clearLine() {
        anchor = nil
        typed = ""
        edited = false
        confirmed = false
        mark = nil
    }

    private mutating func begin(screen: ScreenState) {
        guard anchor == nil, !skipUntilReturn, !screen.isAlternate else { return }
        // The previous line has not been echoed yet, so the cursor is not at a new prompt.
        if let pending, screen.cursorRow <= pending.row {
            skipUntilReturn = true
            return
        }
        var row = screen.cursorRow
        var column = screen.cursorColumn
        var marked = false
        if let mark, mark.row <= row {
            row = mark.row
            column = mark.column
            marked = true
        }
        guard let screenRow = screen.row(row) else { return }
        anchor = Anchor(row: row, column: column, prompt: screenRow.text(from: 0, to: column), marked: marked)
        typed = ""
        edited = false
        confirmed = false
    }

    private mutating func submit(screen: ScreenState) {
        defer {
            clearLine()
            skipUntilReturn = false
        }
        guard !skipUntilReturn, let anchor, !screen.isAlternate, isShellPrompt(anchor) else { return }
        let shown = Self.fullLine(from: anchor, screen: screen)
        pending = Pending(
            anchor: anchor, typed: typed, edited: edited, confirmed: confirmed, lineAtEnter: shown,
            row: screen.cursorRow)
    }

    // MARK: Screen

    /// Call after output has been fed to the emulator. Returns a line that was run.
    @discardableResult
    public mutating func update(screen: ScreenState, resolving extra: ScreenState? = nil) -> String? {
        if screen.isAlternate {
            clearLine()
            pending = nil
            skipUntilReturn = false
            return nil
        }
        var submitted: String?
        if let waiting = pending, screen.cursorRow > waiting.row {
            submitted = Self.resolve(waiting, screen: extra ?? screen)
            pending = nil
        }
        confirm(screen: screen)
        return submitted
    }

    private static func resolve(_ p: Pending, screen: ScreenState) -> String? {
        var line: String?
        if let row = screen.row(p.anchor.row), row.text(from: 0, to: p.anchor.column) == p.anchor.prompt {
            line = fullLine(from: p.anchor, screen: screen)
        } else if p.lineAtEnter == p.typed || (p.edited && p.confirmed) {
            line = p.lineAtEnter
        }
        guard let line, !line.isEmpty else { return nil }
        // Without editing keys the line can only be what was typed. Anything else is
        // program output, or the input was not echoed.
        if !p.edited { return line.hasPrefix(p.typed) ? line : nil }
        // With editing keys, require evidence that input was echoed at all.
        if !p.confirmed, !p.typed.isEmpty, !line.hasPrefix(p.typed) { return nil }
        return line
    }

    private static func fullLine(from anchor: Anchor, screen: ScreenState) -> String? {
        guard let first = screen.row(anchor.row) else { return nil }
        var cells = Array(first.cells.dropFirst(anchor.column))
        var number = anchor.row + 1
        while let next = screen.row(number), next.isWrapped {
            cells += next.cells
            number += 1
        }
        return trimmingRightPrompt(ScreenRow(number: 0, isWrapped: false, cells: cells), from: 0)
    }

    /// Text from a column to the end of the row, without trailing blanks or a right prompt.
    private static func trimmingRightPrompt(_ row: ScreenRow, from column: Int) -> String {
        var text = row.text(from: column, to: row.cells.count)
        while text.last == " " { text.removeLast() }
        guard let gap = text.range(of: "     ", options: .backwards) else { return text }
        // A right prompt ends at the right edge and is separated by a wide gap.
        let lastUsed = row.cells.lastIndex { !$0.isBlank } ?? 0
        guard lastUsed >= row.cells.count - 3 else { return text }
        var kept = String(text[..<gap.lowerBound])
        while kept.last == " " { kept.removeLast() }
        return kept
    }

    private func isShellPrompt(_ anchor: Anchor) -> Bool {
        if anchor.marked { return true }
        var text = Substring(anchor.prompt)
        while text.last == " " { text = text.dropLast() }
        guard let last = text.last else { return false }
        if text.hasPrefix("➜") { return true }
        if "$#%❯➜»".contains(last) { return true }
        // fish ends with ">", as do several database and REPL prompts.
        if last == ">" {
            return !text.hasSuffix(">>>") && text.dropLast().contains { "@~/".contains($0) }
        }
        return false
    }

    /// Finds the prompt again after the screen was redrawn or scrolled.
    private func relocated(_ anchor: Anchor, screen: ScreenState) -> Anchor? {
        guard anchor.prompt.contains(where: { $0 != " " }) else { return nil }
        for row in screen.rows.reversed() where row.number <= screen.cursorRow && !row.isWrapped {
            if row.text(from: 0, to: anchor.column) == anchor.prompt {
                var moved = anchor
                moved.row = row.number
                return moved
            }
        }
        return nil
    }

    private func isValid(_ anchor: Anchor, screen: ScreenState) -> Bool {
        guard let row = screen.row(anchor.row), row.text(from: 0, to: anchor.column) == anchor.prompt,
              screen.cursorRow > anchor.row || (screen.cursorRow == anchor.row && screen.cursorColumn >= anchor.column)
        else { return false }
        // Every row below the prompt must be a soft wrap of it.
        var number = anchor.row + 1
        while number <= screen.cursorRow {
            guard let next = screen.row(number), next.isWrapped else { return false }
            number += 1
        }
        return true
    }

    private func read(_ anchor: Anchor, screen: ScreenState) -> TrackedLine? {
        guard isValid(anchor, screen: screen), let cursorRow = screen.row(screen.cursorRow) else { return nil }
        var text = ""
        for number in anchor.row...screen.cursorRow {
            guard let row = screen.row(number) else { return nil }
            text += row.text(
                from: number == anchor.row ? anchor.column : 0,
                to: number == screen.cursorRow ? screen.cursorColumn : row.cells.count)
        }
        var after = Self.trimmingRightPrompt(cursorRow, from: screen.cursorColumn)
        if after.allSatisfy({ $0 == " " }) { after = "" }
        if let next = screen.row(screen.cursorRow + 1), next.isWrapped, next.cells.contains(where: { !$0.isBlank }) {
            after += "…"
        }
        return TrackedLine(text: text, isAtEnd: after.isEmpty)
    }

    private mutating func confirm(screen: ScreenState) {
        guard var current = anchor else { return }
        if !isValid(current, screen: screen) {
            guard let moved = relocated(current, screen: screen), isValid(moved, screen: screen) else { return }
            current = moved
            anchor = moved
        }
        guard !confirmed, let line = read(current, screen: screen), !line.text.isEmpty else { return }
        if typed.isEmpty {
            // Only editing keys so far, for example history recall with the up arrow.
            confirmed = edited
        } else if typed.hasPrefix(line.text) || line.text.hasPrefix(typed) {
            confirmed = true
        }
    }

    /// The line at the cursor, or nil when completion must stay quiet: a full screen
    /// program, a password prompt, a prompt that isn't a shell, or a lost position.
    public func current(screen: ScreenState) -> TrackedLine? {
        guard !screen.isAlternate, confirmed, !skipUntilReturn, let anchor, isShellPrompt(anchor),
              let line = read(anchor, screen: screen) else { return nil }
        guard !edited, !typed.isEmpty, line.text != typed else { return line }
        // In the last column the emulator leaves the cursor on the character just written
        // until the next one wraps it, and doesn't say so.
        if let row = screen.row(screen.cursorRow), screen.cursorColumn == row.cells.count - 1,
           line.text + row.text(from: screen.cursorColumn, to: row.cells.count) == typed {
            return TrackedLine(text: typed, isAtEnd: true)
        }
        // While echo is still in flight the screen lags behind what was typed.
        return nil
    }
}
