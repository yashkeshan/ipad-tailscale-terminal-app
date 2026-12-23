import TotominalKit
import GameController
import SwiftUI
import UIKit

/// Suggestions and the extra key row, floating above the terminal.
struct BottomBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.verticalSizeClass) private var heightClass
    let session: PaneSession
    /// The sparkles button at the end of the suggestion bar.
    var onAssistant: () -> Void = {}
    @State private var hasHardwareKeyboard = GCKeyboard.coalesced != nil

    private var showsKeys: Bool {
        switch model.settings.keyRow {
        case .always: true
        case .never: false
        case .automatic: !hasHardwareKeyboard
        }
    }

    var body: some View {
        // An iPhone on its side has room for only a few lines, so both share one row.
        let isShort = heightClass == .compact
        let layout = isShort ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 8))
        layout {
            if model.settings.suggestionBarEnabled {
                SuggestionBar(
                    session: session,
                    accent: Color(model.theme(for: session.target, systemScheme: colorScheme).accent),
                    onAssistant: onAssistant)
            }
            if showsKeys {
                KeyRow(session: session)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, isShort ? 0 : 4)
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in
            hasHardwareKeyboard = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in
            hasHardwareKeyboard = GCKeyboard.coalesced != nil
        }
    }
}

/// Three equal places, like the system keyboard's bar, or as many as are needed where three
/// would cut words short. Its height changes only with the text size, so arriving suggestions
/// don't resize the terminal, and nothing in it animates.
private struct SuggestionBar: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    let session: PaneSession
    let accent: Color
    let onAssistant: () -> Void
    /// What was drawn when a finger went down, shown until it lifts.
    @State private var held: [Suggestion]?
    @ScaledMetric(relativeTo: .callout) private var height = 52.0

    var body: some View {
        let shown = held ?? session.controller.completions.suggestions
        GlassEffectContainer {
            HStack(spacing: 0) {
                if shown.isEmpty {
                    folder
                } else {
                    ForEach(0..<(sizeClass == .compact ? shown.count : CompletionEngine.limit), id: \.self) { index in
                        if index > 0 { separator }
                        if index < shown.count {
                            slot(shown[index], isFirst: index == 0, shown: shown)
                        } else {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
                separator
                Button(action: onAssistant) {
                    Image(systemName: "sparkles")
                        .foregroundStyle(accent)
                        .frame(width: 56)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Command Assistant")
                .accessibilityIdentifier("bar-assistant")
            }
            .frame(height: heightClass == .compact ? height * 44 / 52 : height)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
        }
        // Larger sizes would leave no room for the command itself.
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .transaction { $0.animation = nil }
    }

    private var separator: some View {
        Divider().padding(.vertical, 8)
    }

    /// Where the shell is, when there is nothing to suggest.
    private var folder: some View {
        HStack(spacing: 8) {
            if let directory = session.controller.workingDirectory {
                Image(systemName: "folder")
                Text(directory)
                    .font(.callout.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("bar-folder")
    }

    private func slot(_ suggestion: Suggestion, isFirst: Bool, shown: [Suggestion]) -> some View {
        Button {
            // The session refuses one that no longer fits the line.
            if session.controller.accept(suggestion) { PracticeTips.used(SuggestionTip()) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon(suggestion))
                    .font(.footnote)
                    .foregroundStyle(isFirst ? AnyShapeStyle(accent) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    title(suggestion)
                        .font(.callout.monospaced().bold())
                    Text(suggestion.detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(SlotStyle { pressed in held = pressed ? shown : nil })
        .contextMenu {
            // Whole lines can be turned down: the user's own, and ideas for an empty line.
            if suggestion.kind == .history || suggestion.kind == .next || suggestion.insertion == suggestion.title {
                Button("Don't suggest this", systemImage: "nosign", role: .destructive) {
                    held = nil
                    session.controller.block(suggestion)
                }
            }
        }
        .accessibilityLabel(suggestion.resultingLine)
        .accessibilityHint(suggestion.detail)
        .accessibilityIdentifier("suggestion-\(suggestion.title)")
    }

    /// The whole line it would give, so every place reads the same way. A completed word
    /// stands alone when the line doesn't fit.
    @ViewBuilder private func title(_ suggestion: Suggestion) -> some View {
        let line = Text(suggestion.resultingLine).lineLimit(1).truncationMode(.middle)
        if suggestion.title == suggestion.resultingLine {
            line
        } else {
            ViewThatFits(in: .horizontal) {
                line.fixedSize()
                Text(suggestion.title).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.8)
            }
        }
    }

    private func icon(_ suggestion: Suggestion) -> String {
        switch suggestion.kind {
        case .history: suggestion.detail == "Often next" ? "arrow.right" : "clock"
        case .next: "arrow.right"
        case .command, .subcommand: "terminal"
        case .option: "slider.horizontal.3"
        case .path: suggestion.title.hasSuffix("/") ? "folder" : "doc"
        case .branch: "arrow.triangle.branch"
        case .correction: "wand.and.sparkles"
        }
    }
}

/// A flat place in the bar that reports when a finger is on it.
private struct SlotStyle: ButtonStyle {
    let onPress: (Bool) -> Void

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.12 : 0), in: .rect(cornerRadius: 12))
            .onChange(of: configuration.isPressed) { _, pressed in onPress(pressed) }
    }
}

private struct KeyRow: View {
    let session: PaneSession

    private let keys: [(String, SpecialKey, String)] = [
        ("esc", .escape, "Escape"), ("tab", .tab, "Tab"), ("←", .left, "Left arrow"), ("↑", .up, "Up arrow"),
        ("↓", .down, "Down arrow"), ("→", .right, "Right arrow"),
    ]

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 4) {
                HStack(spacing: 4) {
                    button("ctrl", "Control", selected: session.controlActive) { session.toggleControl() }
                    button("alt", "Alt", selected: session.altActive) { session.toggleAlt() }
                    ForEach(keys, id: \.2) { key in
                        button(key.0, key.2) { session.press(key.1) }
                    }
                    ForEach(["|", "~", "/", "-"], id: \.self) { character in
                        button(character, character) { session.press(character: character) }
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
    }

    private func button(_ title: String, _ label: String, selected: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.callout.monospaced().weight(selected ? .bold : .regular))
                .frame(minWidth: 48, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(
            selected ? .regular.tint(.accentColor.opacity(0.5)).interactive() : .regular.interactive(), in: .capsule)
        .accessibilityLabel(label)
        .accessibilityIdentifier("key-\(label)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
