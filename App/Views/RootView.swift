import TotominalKit
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var window = WindowState()
    @SceneStorage("workspace") private var savedWorkspace = Data()
    @State private var restored = false

    var body: some View {
        @Bindable var window = window
        let theme = model.theme(for: window.workspace.focusedPane?.target, systemScheme: colorScheme)
        let chrome = model.theme(systemScheme: colorScheme)
        NavigationSplitView(columnVisibility: $window.columnVisibility, preferredCompactColumn: $window.compactColumn) {
            HostListView(window: window) { window.compactColumn = .detail }
        } detail: {
            WorkspaceView(window: window)
        }
        .tint(Color(theme.accent))
        // Over the whole window, so that a small split pane doesn't cut the list off.
        .overlay {
            if showsHeldList {
                HeldShortcuts().environment(\.appTheme, chrome)
            }
        }
        .background(WindowStyle(style: windowStyle(theme)) { [weak window] in window?.scene = $0 })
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
        .sheet(isPresented: $window.showingShortcuts) {
            NavigationStack {
                ShortcutsView().toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { window.showingShortcuts = false }.accessibilityIdentifier("shortcuts-done")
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
        .alert("Totominal", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.notices.first ?? "")
        }
        // Outside the sheets, so that they get it too.
        .environment(\.appTheme, chrome)
        .onAppear(perform: restore)
        .onChange(of: model.storageReady) { restore() }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.protectedDataDidBecomeAvailableNotification)
        ) { _ in
            model.reloadUnreadableStorage()
        }
        .onChange(of: window.workspace) { _, workspace in
            guard restored else { return }
            savedWorkspace = (try? JSONEncoder().encode(workspace)) ?? Data()
            model.remember(workspace)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { window.focusedSession?.commandKey(held: false) }
            if phase == .background { model.enteredBackground() }
            if phase == .active {
                model.enteredForeground()
                model.reloadUnreadableStorage()
            }
        }
    }

    private func windowStyle(_ theme: AppTheme) -> UIUserInterfaceStyle {
        guard model.settings.matchSystemAppearance else { return theme.isDark ? .dark : .light }
        #if DEBUG
        if let forced = UITestSupport.forcedStyle { return forced }
        #endif
        return .unspecified
    }

    /// Waits for any sheet to close, since an alert can't be shown over one from here.
    private var noticeShown: Binding<Bool> {
        let covered = window.showingSettings || window.showingKeys || window.showingHelp || window.showingShortcuts
            || window.editingHost != nil || !model.settings.hasSeenOnboarding
        return Binding(get: { !covered && !model.notices.isEmpty }, set: { if !$0 { model.dismissNotice() } })
    }

    private var showsHeldList: Bool {
        #if DEBUG
        if UITestSupport.keepsHeldList { return true }
        #endif
        return window.focusedSession?.showsHeldShortcuts == true
    }

    private var onboarding: Binding<Bool> {
        Binding(get: { !model.settings.hasSeenOnboarding }, set: { if !$0 { model.settings.hasSeenOnboarding = true } })
    }

    private func restore() {
        guard !restored else { return }
        window.attach(model)
        var sceneData = savedWorkspace
        #if DEBUG
        if UITestSupport.isActive {
            // Tests restore only the state they name, never a window left by an earlier test.
            sceneData = Data()
            UITestSupport.closeStaleWindows()
        }
        #endif
        guard let workspace = model.restoredWorkspace(from: sceneData) else { return }
        restored = true
        guard window.workspace.tabs.isEmpty else { return }
        window.workspace = workspace
        // The practice shell starts itself. Real computers wait to be asked, unless the
        // user chose otherwise. This runs once, so a failure isn't retried.
        for pane in window.workspace.allPanes {
            if pane.target == .practice {
                model.session(for: pane).connect()
            } else if model.settings.reconnectOnLaunch {
                model.session(for: pane).connectIfNothingToAsk()
            }
        }
    }
}
