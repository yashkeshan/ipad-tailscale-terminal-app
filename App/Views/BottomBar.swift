import TotominalKit
import GameController
import SwiftUI
import UIKit

/// Suggestions and the extra key row, floating above the terminal.
struct BottomBar: View {
    @Environment(AppModel.self) private var model
    let session: PaneSession
    @State private var hasHardwareKeyboard = GCKeyboard.coalesced != nil

    private var showsKeys: Bool {
        switch model.settings.keyRow {
        case .always: true
        case .never: false
        case .automatic: !hasHardwareKeyboard
        }
    }

    var body: some View {
        VStack(spacing: 6) {
            if model.settings.suggestionBarEnabled {
                SuggestionRow(session: session)
            }
            if showsKeys {
                KeyRow(session: session)
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, 4)
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidConnect)) { _ in
            hasHardwareKeyboard = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .GCKeyboardDidDisconnect)) { _ in
            hasHardwareKeyboard = GCKeyboard.coalesced != nil
        }
    }
}

/// Its height never changes, so arriving suggestions don't resize the terminal.
private struct SuggestionRow: View {
    let session: PaneSession
    @Namespace private var glass

    var body: some View {
        ScrollView(.horizontal) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(session.controller.completions.suggestions) { suggestion in
                        Button {
                            session.controller.accept(suggestion)
                        } label: {
                            Text(suggestion.title)
                                .font(.callout.monospaced())
                                .lineLimit(1)
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID(suggestion.id, in: glass)
                        .accessibilityIdentifier("suggestion-\(suggestion.title)")
                        .accessibilityHint(suggestion.detail)
                    }
                }
            }
        }
        .scrollIndicators(.hidden)
        .frame(height: 44)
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
