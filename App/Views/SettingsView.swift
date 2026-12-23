import TotominalKit
import SwiftUI

/// The first page of the settings: every area on a row of its own, with what it is set to.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section { GuidedSetupRow(id: "settings-guided-setup") }.themedRows()
                Section {
                    page("Appearance", "paintpalette.fill", .magenta, value: themeName, id: "appearance-link") {
                        AppearancePage()
                    }
                    page("Keyboard and Terminal", "keyboard.fill", .blue, id: "terminal-link") { TerminalPage() }
                    page("Suggestions", "text.cursor", .green, value: suggestions, id: "suggestions-link") {
                        SuggestionsPage()
                    }
                    page("Command Assistant", "sparkles", .yellow, id: "assistant-link") { AssistantPage() }
                    page("Siri and Spotlight", "magnifyingglass", .cyan, value: model.settings.sharesWithSiri ? "On" : "Off",
                         id: "siri-link") { SiriPage() }
                } header: {
                    GroupTitle("Terminal")
                }
                .themedRows()
                Section {
                    page("SSH Keys", "key.fill", .yellow, value: count(model.keys.keys.count), id: "keys-link") {
                        KeyListView()
                    }
                    page("Trusted Computers", "checkmark.shield.fill", .green, id: "known-hosts") { KnownHostsView() }
                    page("Connection and Safety", "hand.raised.fill", .blue, id: "safety-link") { SafetyPage() }
                } header: {
                    GroupTitle("Computers")
                }
                .themedRows()
                Section {
                    page("Help", "questionmark.circle.fill", .cyan, id: "help-link") { HelpView() }
                    page("Keyboard Shortcuts", "command", .magenta, id: "shortcuts-link") { ShortcutsView() }
                    WebLinkRow(
                        title: "Get Support", symbol: "envelope.fill", tone: .green, url: AppInfo.support, id: "support-link")
                } header: {
                    GroupTitle("Help")
                }
                .themedRows()
                Section {
                    page("About \(AppInfo.name)", "info.circle.fill", .blue, value: AppInfo.version, id: "about-link") {
                        AboutView()
                    }
                    page("Privacy Policy", "lock.fill", .green, id: "privacy-link") { PrivacyView() }
                    page("Terms of Use", "doc.text.fill", .yellow, id: "terms-link") { TermsView() }
                } header: {
                    GroupTitle("About")
                }
                .themedRows()
            }
            .themedPage()
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("settings-form")
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
        }
        .environment(\.closeSheet, CloseSheet(id: "settings-done") { dismiss() })
    }

    private func page<Page: View>(
        _ title: String, _ symbol: String, _ tone: Tone, value: String? = nil, id: String,
        @ViewBuilder destination: @escaping () -> Page
    ) -> some View {
        NavigationLink {
            destination()
        } label: {
            RowLabel(title: title, symbol: symbol, tone: tone, value: value)
        }
        .accessibilityIdentifier(id)
    }

    private var themeName: String {
        Themes.theme(id: model.settings.activeThemeID(systemIsDark: colorScheme == .dark)).name
    }

    private var suggestions: String {
        model.settings.ghostTextEnabled || model.settings.suggestionBarEnabled ? "On" : "Off"
    }

    private func count(_ number: Int) -> String { number == 0 ? "None" : "\(number)" }
}
