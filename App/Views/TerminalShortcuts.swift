import TotominalKit
import SwiftUI

/// Every shortcut on one screen, in columns, shown while Command is held.
struct HeldShortcuts: View {
    @Environment(\.appTheme) private var theme

    private enum Line: Hashable {
        case header(String)
        case row(title: String, keys: String)
    }

    private static let lines: [Line] = {
        var lines: [Line] = []
        for menu in ShortcutMenu.allCases {
            lines.append(.header(menu.rawValue))
            lines += Shortcuts.inMenu(menu).compactMap { shortcut in
                shortcut.keys.map { Line.row(title: shortcut.title, keys: $0.symbols) }
            }
        }
        lines.append(.header("Sent to the shell"))
        lines += Shortcuts.sentToShell.map { Line.row(title: $0.meaning, keys: $0.keys) }
        return lines
    }()

    var body: some View {
        GeometryReader { geometry in
            let columns = geometry.size.width >= 1000 ? 4 : geometry.size.width >= 700 ? 3 : 2
            // The largest of these that fits the height.
            ViewThatFits(in: .vertical) {
                grid(columns, .callout)
                grid(columns, .footnote)
                grid(columns, .caption)
                grid(columns, .caption2)
                ScrollView { grid(columns, .caption2) }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .padding(12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("held-shortcuts")
        .allowsHitTesting(false)
    }

    private func grid(_ columns: Int, _ font: Font) -> some View {
        HStack(alignment: .top, spacing: 20) {
            ForEach(Array(Self.split(into: columns).enumerated()), id: \.offset) { _, column in
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(column, id: \.self) { line in
                        row(line)
                    }
                }
                .frame(maxWidth: 300, alignment: .topLeading)
            }
        }
        .font(font)
        .padding(16)
        .foregroundStyle(Color(theme.text))
        .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(Color(theme.secondaryText).opacity(0.4)))
    }

    @ViewBuilder private func row(_ line: Line) -> some View {
        switch line {
        case .header(let title):
            Text(title).bold().foregroundStyle(Color(theme.accent)).padding(.top, 4)
        case .row(let title, let keys):
            HStack(spacing: 8) {
                Text(title).lineLimit(1)
                Spacer(minLength: 4)
                Text(keys).monospaced().foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
            }
            .minimumScaleFactor(0.7)
            .accessibilityElement(children: .combine)
        }
    }

    /// Columns of about equal length, with no heading left at the foot of one.
    private static func split(into count: Int) -> [[Line]] {
        let length = (lines.count + count - 1) / count
        var columns: [[Line]] = [[]]
        for line in lines {
            var isHeader = false
            if case .header = line { isHeader = true }
            let used = columns[columns.count - 1].count
            if columns.count < count, used >= length || (isHeader && used >= length - 1) {
                columns.append([])
            }
            columns[columns.count - 1].append(line)
        }
        return columns
    }
}
