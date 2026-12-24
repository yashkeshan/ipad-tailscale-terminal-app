import TotominalKit
import SwiftUI
import UIKit

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.verticalSizeClass) private var heightClass
    @State private var window = WindowState()
    @SceneStorage("workspace") private var savedWorkspace = Data()
    @State private var restored = false
    @State private var rememberedWorkspace = Workspace()
    @State private var windowID = UUID()
    /// Setup was asked for from a sheet, and starts once that has gone.
    @State private var setupPending = false
    /// The plain form was asked for from the guide, and opens once that has gone.
    @State private var formPending = false
    /// Such as an iPhone Duo's outer screen, where half the height can't hold an answer.
    @State private var isShort = false
    private var router: IntentRouter { IntentRouter.shared }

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
        .onGeometryChange(for: Bool.self) {
            // The keyboard is part of the safe area, and doesn't make the screen shorter.
            $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom < 700
        } action: { isShort = $0 }
        .sheet(isPresented: $window.showingSettings, onDismiss: startPendingSetup) { SettingsView() }
        .sheet(isPresented: $window.showingKeys) { KeysSheet() }
        .sheet(isPresented: $window.showingHelp, onDismiss: startPendingSetup) {
            NavigationStack { HelpView() }
                .environment(\.closeSheet, CloseSheet(id: "help-done") { window.showingHelp = false })
        }
        .sheet(isPresented: $window.showingShortcuts) {
            NavigationStack { ShortcutsView() }
                .environment(\.closeSheet, CloseSheet(id: "shortcuts-done") { window.showingShortcuts = false })
        }
        .sheet(item: $window.editingHost) { HostEditorView(host: $0) }
        .sheet(isPresented: $window.showingAssistant) {
            AssistantView(window: window)
                .presentationDetents([isShort ? .fraction(0.75) : .medium, .large])
        }
        .sheet(isPresented: onboarding, onDismiss: openPendingForm) {
            OnboardingView(
                firstRun: !model.settings.hasSeenOnboarding,
                openPractice: {
                    window.open(.practice)
                    window.compactColumn = .detail
                },
                enterDetails: {
                    formPending = true
                    finishSetup()
                },
                connect: connect, finish: finishSetup)
            .interactiveDismissDisabled()
        }
        .alert("Totominal", isPresented: noticeShown) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.notices.first ?? "")
        }
        // Outside the sheets, so that they get it too.
        .environment(\.appTheme, chrome)
        .environment(\.isRoomy, widthClass == .regular && heightClass == .regular)
        .environment(\.guidedSetup, GuidedSetupAction(window: windowID, start: startSetup))
        .onAppear(perform: restore)
        .onChange(of: model.storageReady) { restore() }
        .onReceive(NotificationCenter.default.publisher(
            for: UIApplication.protectedDataDidBecomeAvailableNotification)
        ) { _ in
            model.reloadUnreadableStorage()
        }
        .onChange(of: window.workspace) { rememberTabs() }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { window.focusedSession?.commandKey(held: false) }
            if phase == .background {
                // Again, because SwiftUI may skip a change that follows another in one frame.
                rememberTabs()
                model.enteredBackground()
            }
            if phase == .active {
                model.enteredForeground()
                model.reloadUnreadableStorage()
                router.becameFront(windowID)
                takeRequest()
            }
        }
        .onChange(of: router.pending) { takeRequest() }
        .onReceive(NotificationCenter.default.publisher(for: UIWindow.didBecomeKeyNotification)) { note in
            if let scene = window.scene, (note.object as? UIWindow)?.windowScene === scene {
                router.becameFront(windowID)
            }
        }
        .onDisappear { router.closed(windowID) }
    }

    private func rememberTabs() {
        // A window without tabs must not replace what another window saved.
        guard restored, window.workspace != rememberedWorkspace else { return }
        rememberedWorkspace = window.workspace
        savedWorkspace = (try? JSONEncoder().encode(window.workspace)) ?? Data()
        model.remember(window.workspace)
    }

    // MARK: Guided setup

    private func startSetup() {
        if window.showingHelp || window.showingSettings {
            setupPending = true
            window.showingHelp = false
            window.showingSettings = false
        } else {
            window.showingSetup = true
        }
    }

    private func startPendingSetup() {
        guard setupPending else { return }
        setupPending = false
        window.showingSetup = true
    }

    private func openPendingForm() {
        guard formPending else { return }
        formPending = false
        window.editingHost = .empty
    }

    private func finishSetup() {
        model.settings.hasSeenOnboarding = true
        window.showingSetup = false
    }

    private func connect(_ host: HostProfile, password: String) {
        window.open(.host(host.id))
        window.compactColumn = .detail
        // Given to the new pane, so that it isn't asked for twice.
        if !password.isEmpty { window.focusedSession?.connect(password: password, save: host.savePassword) }
    }

    // MARK: Siri, Spotlight and Shortcuts

    private func takeRequest() {
        guard restored, scenePhase == .active, let request = router.take(for: windowID) else { return }
        let wasCovered = window.hasSheet || !model.settings.hasSeenOnboarding
        // Someone who asked for something specific doesn't need the welcome first.
        finishSetup()
        window.showingSettings = false
        window.showingKeys = false
        window.showingHelp = false
        window.showingShortcuts = false
        window.editingHost = nil
        window.pendingClose = nil
        Task {
            // One sheet has to leave before another can arrive.
            if wasCovered { try? await Task.sleep(for: .milliseconds(600)) }
            perform(request)
        }
    }

    private func perform(_ request: IntentRequest) {
        switch request {
        case .connect(let id):
            guard model.host(id) != nil else { return }
            openFromIntent(.host(id))
        case .practice:
            openFromIntent(.practice)
        case .suggest(let words):
            window.assistantQuery = words
            window.showingAssistant = true
        case .typePinned(let commandID, let hostID):
            guard model.host(hostID) != nil,
                  let pinned = model.pinned.first(where: { $0.id == commandID }),
                  PinnedStore.problem(with: pinned.command) == nil else {
                model.tell("That computer or pinned command is no longer saved.")
                return
            }
            openFromIntent(.host(hostID))
            if let session = window.focusedSession { PinnedTyping.start(pinned.command, in: session, model: model) }
        }
    }

    private func openFromIntent(_ target: PaneTarget) {
        window.showingAssistant = false
        window.open(target)
        window.compactColumn = .detail
        // The system already knows about this one.
        if let pane = window.workspace.focusedPane { model.connectsByItself(pane.id) }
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
        let covered = window.hasSheet || window.pendingClose != nil || !model.settings.hasSeenOnboarding
        return Binding(get: { !covered && !model.notices.isEmpty }, set: { if !$0 { model.dismissNotice() } })
    }

    private var showsHeldList: Bool {
        #if DEBUG
        if UITestSupport.keepsHeldList { return true }
        #endif
        return window.focusedSession?.showsHeldShortcuts == true
    }

    private var onboarding: Binding<Bool> {
        Binding(
            get: { !model.settings.hasSeenOnboarding || window.showingSetup },
            set: { if !$0 { finishSetup() } })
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
                model.connectsByItself(pane.id)
                model.session(for: pane).connectIfNothingToAsk()
            }
        }
        takeRequest()
    }
}
