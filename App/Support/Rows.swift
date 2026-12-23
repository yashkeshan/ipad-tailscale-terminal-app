import TotominalKit
import SwiftUI

/// The colour of a row's symbol. They come from the theme, so every theme has its own set.
enum Tone: Int {
    case green = 2, yellow = 3, blue = 4, magenta = 5, cyan = 6
}

/// A symbol on a small coloured square, so that a row can be found by shape and colour.
struct IconTile: View {
    @Environment(\.appTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var scale = 1.0
    let symbol: String
    let tone: Tone
    var size = 30.0

    var body: some View {
        let colours = theme.tile(tone.rawValue)
        // Grows with the text, but never enough to crowd it out.
        let side = size * min(scale, 1.6)
        Image(systemName: symbol)
            .font(.system(size: side * 0.5, weight: .semibold))
            .foregroundStyle(Color(colours.ink))
            .frame(width: side, height: side)
            .background(Color(colours.fill), in: RoundedRectangle(cornerRadius: side * 0.27, style: .continuous))
            .accessibilityHidden(true)
    }
}

/// What every row of a page looks like: a symbol, a title, a line of explanation and,
/// at the end, the current value.
struct RowLabel: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.dynamicTypeSize) private var typeSize
    let title: String
    var symbol: String?
    var tone = Tone.blue
    var detail: String?
    var value: String?

    var body: some View {
        // Large text needs the whole width, so the value moves underneath.
        let stacked = typeSize.isAccessibilitySize
        HStack(spacing: 14) {
            if let symbol { IconTile(symbol: symbol, tone: tone) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundStyle(Color(theme.text))
                if let detail { quiet(detail).font(.subheadline) }
                if stacked, let value { quiet(value) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !stacked, let value { quiet(value).lineLimit(1) }
        }
        .padding(.vertical, 2)
    }

    private func quiet(_ text: String) -> some View {
        Text(text).foregroundStyle(Color(theme.secondaryText))
    }
}

/// A row that opens a web page. The address and the arrow say that it leaves the app.
struct WebLinkRow: View {
    @Environment(\.appTheme) private var theme
    let title: String
    let symbol: String
    var tone = Tone.blue
    let url: URL
    let id: String

    private var site: String {
        let host = url.host() ?? ""
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    var body: some View {
        Link(destination: url) {
            HStack(spacing: 12) {
                RowLabel(title: title, symbol: symbol, tone: tone, detail: site)
                Image(systemName: "arrow.up.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color(theme.secondaryText))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
        .accessibilityHint("Opens in your browser")
        .accessibilityIdentifier(id)
    }
}

/// A row that does something, in the accent colour so that it doesn't read as plain text.
struct ActionRow: View {
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    let title: String
    var symbol: String?
    var isDestructive = false
    let id: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 14) {
                if let symbol {
                    Image(systemName: symbol).frame(width: 30).accessibilityHidden(true)
                }
                Text(title).frame(maxWidth: .infinity, alignment: .leading)
            }
            .foregroundStyle(Color(!isEnabled ? theme.secondaryText : isDestructive ? theme.danger : theme.accent))
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier(id)
    }
}

/// A switch with a line that says what it does.
struct ToggleRow: View {
    @Environment(\.appTheme) private var theme
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    let id: String

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let detail {
                    Text(detail).font(.subheadline).foregroundStyle(Color(theme.secondaryText))
                }
            }
        }
        .accessibilityIdentifier(id)
    }
}

/// The way in to adding a computer, the same on every page that offers it.
struct GuidedSetupRow: View {
    @Environment(\.guidedSetup) private var guidedSetup
    let id: String

    var body: some View {
        if let guidedSetup {
            Button(action: guidedSetup.start) {
                HStack {
                    RowLabel(
                        title: "Add a computer", symbol: "plus", tone: .green,
                        detail: "Step by step, from turning on SSH to signing in")
                    Chevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
        }
    }
}

/// The mark at the end of a row that opens something but isn't a `NavigationLink`.
struct Chevron: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        Image(systemName: "chevron.forward")
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Color(theme.secondaryText).opacity(0.7))
            .accessibilityHidden(true)
    }
}

/// The title of a group of rows.
struct GroupTitle: View {
    @Environment(\.appTheme) private var theme
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Color(theme.secondaryText))
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// An explanation under a group of rows, quieter than the rows.
struct GroupNote: View {
    @Environment(\.appTheme) private var theme
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(Color(theme.secondaryText))
    }
}

/// A page with nothing on it yet, and what would put something there.
struct EmptyPage: View {
    @Environment(\.appTheme) private var theme
    let title: String
    let symbol: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundStyle(Color(theme.accent))
                .accessibilityHidden(true)
            Text(title).font(.title3.bold())
            Text(detail)
                .foregroundStyle(Color(theme.secondaryText))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 48)
        .accessibilityElement(children: .combine)
    }
}

/// Keys drawn as keys. Combinations are separated by spaces, and lowercase words such as
/// "or" between them are written out.
struct KeyCaps: View {
    @Environment(\.appTheme) private var theme
    let keys: String

    init(_ keys: String) { self.keys = keys }

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(keys.split(separator: " ").enumerated()), id: \.offset) { _, part in
                if part.allSatisfy(\.isLowercase) {
                    Text(part).font(.footnote).foregroundStyle(Color(theme.secondaryText))
                } else {
                    HStack(spacing: 2) {
                        ForEach(Array(Self.caps(of: String(part)).enumerated()), id: \.offset) { _, cap in
                            Text(cap)
                                .font(.footnote.weight(.medium))
                                .padding(.horizontal, 5)
                                .frame(minWidth: 24, minHeight: 24)
                                .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(theme.separator)))
                        }
                    }
                }
            }
        }
        .fixedSize()
    }

    /// "⇧⌘D" is three keys and "F12" is one.
    private static func caps(of part: String) -> [String] {
        part.count > 1 && part.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
            ? [part] : part.map(String.init)
    }
}

/// Instructions to follow in order, each with a command to copy if it has one.
struct NumberedSteps: View {
    @Environment(\.appTheme) private var theme
    @ScaledMetric(relativeTo: .body) private var size = 26.0
    let steps: [SetupStep]
    /// The identifiers of the command and its copy button, when a page has only one.
    var commandID = "step-command"
    var copyID = "setup-copy"

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .top, spacing: 14) {
                    Text("\(index + 1)")
                        .font(.subheadline.bold())
                        .foregroundStyle(Color(theme.onAccent))
                        .frame(width: size, height: size)
                        .background(Color(theme.accent), in: Circle())
                        .accessibilityLabel("Step \(index + 1)")
                    VStack(alignment: .leading, spacing: 10) {
                        Text(step.text).padding(.top, 2)
                        if let command = step.command {
                            CopyableCommand(command: command, textID: commandID, copyID: copyID)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }
}

/// A command to run on the other computer, with a button that copies it.
struct CopyableCommand: View {
    @Environment(\.appTheme) private var theme
    let command: String
    var textID = "step-command"
    var copyID = "setup-copy"
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            Text(command)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(textID)
            Button {
                AppPasteboard.string = command
                copied = true
            } label: {
                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                    .labelStyle(.titleAndIcon)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Color(theme.accent))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(copied ? "Copied" : "Copy \(command.prefix(40))")
            .accessibilityIdentifier(copyID)
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 4)
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(theme.separator)))
        .onChange(of: command) { copied = false }
    }
}

/// A few lines of a terminal in a theme.
struct TerminalSample: View {
    let theme: AppTheme
    var fontSize = 13.0
    var cursor: CursorShape?
    /// Larger where it is a whole row of a list, to follow the row's own corners.
    var cornerRadius = 12.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(prompt)git diff")
            Text("- rate = 0.01").foregroundStyle(Color(theme.ansi[1]))
            Text("+ rate = 0.003").foregroundStyle(Color(theme.ansi[2]))
            Text("# a smaller step").foregroundStyle(Color(theme.ansi[8]))
            if let cursor {
                HStack(spacing: 0) {
                    prompt
                    self.cursor(cursor)
                }
            }
        }
        .font(.system(size: fontSize, design: .monospaced))
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .foregroundStyle(Color(theme.foreground))
        .background(Color(theme.background), in: RoundedRectangle(cornerRadius: cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius).strokeBorder(Color(theme.separator)))
    }

    private var prompt: Text {
        Text("\(Text("me@host").foregroundStyle(Color(theme.ansi[2])))\(Text(":~/project").foregroundStyle(Color(theme.ansi[4])))$ ")
    }

    private func cursor(_ shape: CursorShape) -> some View {
        let cell = CGSize(width: fontSize * 0.6, height: fontSize * 1.2)
        return Rectangle()
            .fill(Color(theme.cursor))
            .frame(width: shape == .bar ? 2 : cell.width, height: shape == .underline ? 2 : cell.height)
            .frame(width: cell.width, height: cell.height, alignment: shape == .underline ? .bottomLeading : .leading)
    }
}

/// The app's icon, drawn here because an app can't show its own icon file.
struct AppMark: View {
    @Environment(\.appTheme) private var theme
    var size = 88.0

    private struct Bar {
        let rect: CGRect, light: UInt32, dark: UInt32

        init(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ light: UInt32, _ dark: UInt32) {
            rect = CGRect(x: x, y: y, width: width, height: height)
            self.light = light
            self.dark = dark
        }
    }

    /// The layers of AppIcon.icon, on its canvas of 1024 by 1024.
    private static let bars: [Bar] = [
        Bar(462, 112, 100, 236, 0xF29100, 0xFFB53D),
        Bar(172, 376, 418.6, 92, 0x17324D, 0xFFF1DC), Bar(418.2, 494, 373.8, 92, 0x17324D, 0xFFF1DC),
        Bar(322, 612, 212.4, 92, 0x17324D, 0xFFF1DC), Bar(472, 844, 80, 80, 0x17324D, 0xFFF1DC),
        Bar(616.6, 376, 235.4, 92, 0xFF6B4A, 0xFF7D5E), Bar(560.4, 612, 141.6, 92, 0xFF6B4A, 0xFF7D5E),
        Bar(232, 494, 160.2, 92, 0x1F9A86, 0x3CC7AE), Bar(412, 730, 200, 92, 0x1F9A86, 0x3CC7AE),
    ]

    private static func colour(_ hex: UInt32) -> Color {
        Color(RGB(UInt8(hex >> 16 & 0xFF), UInt8(hex >> 8 & 0xFF), UInt8(hex & 0xFF)))
    }

    var body: some View {
        let dark = theme.isDark
        let ground = (dark ? [0x1B2B3F, 0x0C1520] : [0xFFF6E6, 0xFFD9B0]).map(Self.colour)
        let shape = RoundedRectangle(cornerRadius: size * 0.225, style: .continuous)
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 1024, y: canvas.height / 1024)
            context.translateBy(x: 400, y: 890)
            context.rotate(by: .degrees(14))
            context.translateBy(x: -512, y: -900)
            for bar in Self.bars {
                let radius = bar.rect.height > 200 ? 24 : bar.rect.height / 2
                context.fill(
                    Path(roundedRect: bar.rect, cornerRadius: radius),
                    with: .color(Self.colour(dark ? bar.dark : bar.light)))
            }
        }
        .frame(width: size, height: size)
        .background(LinearGradient(colors: ground, startPoint: .top, endPoint: .bottom))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(theme.separator).opacity(0.6)))
        .accessibilityHidden(true)
    }
}

extension View {
    /// A text field on a themed page, at least as high as a finger needs.
    func themedField() -> some View { modifier(ThemedField()) }
    /// The colour of something to tap that has no background of its own.
    func accentText() -> some View { modifier(AccentText()) }
}

private struct ThemedField: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color(theme.surface), in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color(theme.separator)))
    }
}

private struct AccentText: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        content.foregroundStyle(Color(theme.accent))
    }
}
