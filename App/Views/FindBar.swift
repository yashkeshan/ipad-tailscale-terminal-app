import TotominalKit
import SwiftUI

struct FindBar: View {
    let window: WindowState
    let session: PaneSession
    let theme: AppTheme
    @State private var term = ""
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("Find in terminal", text: $term)
                .textFieldStyle(.roundedBorder)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.search)
                .onSubmit { session.find(term, backwards: true) }
                .onChange(of: term) { session.find(term, backwards: true) }
                .accessibilityIdentifier("find-field")
            Text(session.searchSummary)
                .font(.footnote.monospacedDigit())
                .lineLimit(1)
                .accessibilityIdentifier("find-summary")
            Button("Previous match", systemImage: "chevron.up") { session.find(term, backwards: true) }
                // For when the find field has the focus; a terminal handles these itself.
                .keyboardShortcut("g", modifiers: [.command, .shift])
                .accessibilityIdentifier("find-previous")
            Button("Next match", systemImage: "chevron.down") { session.find(term, backwards: false) }
                .keyboardShortcut("g", modifiers: .command)
                .accessibilityIdentifier("find-next")
            Button("Done") {
                session.endSearch()
                window.showingFind = false
            }
            .accessibilityIdentifier("find-done")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.bordered)
        .padding(8)
        .background(Color(theme.surface))
        .foregroundStyle(Color(theme.text))
        .onAppear {
            term = session.searchTerm
            focused = true
        }
        .onDisappear { session.endSearch() }
    }
}
