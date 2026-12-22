import TotominalKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var window = WindowState()
    @SceneStorage("workspace") private var savedWorkspace = Data()
    @State private var restored = false
    @State private var compactColumn = NavigationSplitViewColumn.detail

    var body: some View {
        @Bindable var window = window
        let theme = model.theme(for: window.workspace.focusedPane?.target, systemScheme: colorScheme)
        NavigationSplitView(preferredCompactColumn: $compactColumn) {
            HostListView(window: window) { compactColumn = .detail }
        } detail: {
            WorkspaceView(window: window)
        }
        .tint(Color(theme.accent))
        .preferredColorScheme(model.settings.matchSystemAppearance ? nil : (theme.isDark ? .dark : .light))
        .focusedSceneValue(\.windowState, window)
        .sheet(isPresented: $window.showingSettings) { SettingsView() }
        .sheet(isPresented: $window.showingKeys) { KeysSheet() }
        .sheet(isPresented: $window.showingHelp) {
            NavigationStack {
                HelpView().toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { window.showingHelp = false }
                    }
                }
            }
        }
        .sheet(item: $window.editingHost) { HostEditorView(host: $0) }
        .sheet(isPresented: onboarding) {
            OnboardingView(openPractice: { window.open(.practice) }) {
                model.settings.hasSeenOnboarding = true
            }
            .interactiveDismissDisabled()
        }
        .onAppear(perform: restore)
        .onChange(of: window.workspace) { _, workspace in
            savedWorkspace = (try? JSONEncoder().encode(workspace)) ?? Data()
            model.remember(workspace)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.enteredBackground() }
            if phase == .active { model.enteredForeground() }
        }
    }

    private var onboarding: Binding<Bool> {
        Binding(get: { !model.settings.hasSeenOnboarding }, set: { if !$0 { model.settings.hasSeenOnboarding = true } })
    }

    private func restore() {
        guard !restored else { return }
        restored = true
        window.attach(model)
        window.workspace = model.restoredWorkspace(from: savedWorkspace)
        // The practice shell starts itself. Real computers wait to be asked.
        for pane in window.workspace.allPanes where pane.target == .practice {
            model.session(for: pane).connect()
        }
    }
}
