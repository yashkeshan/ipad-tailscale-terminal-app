import TotominalKit
import SwiftUI
import UIKit

struct WorkspaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.openWindow) private var openWindow
    let window: WindowState
    @State private var width = 0.0

    /// Set to false to keep the tabs under the navigation bar at every width.
    private static let tabsShareToolbar = true
    /// Room left in the bar for the tools, the sidebar button and window controls.
    private var toolbarReserve: Double { isPhone ? 240 : 360 }

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    /// On an iPhone only when it lies on its side, where a row of tabs would cost a third of
    /// what the keyboard leaves.
    private var tabsInToolbar: Bool {
        Self.tabsShareToolbar && !window.workspace.tabs.isEmpty
            && (isPhone ? heightClass == .compact : sizeClass == .regular)
    }

    var body: some View {
        let session = window.focusedSession
        let theme = model.theme(for: window.workspace.focusedPane?.target, systemScheme: colorScheme)
        ZStack {
            Color(theme.background).ignoresSafeArea()
            if let tab = window.workspace.selected {
                PaneArea(window: window, tab: tab, chromeTheme: theme)
                    .overlay(alignment: .bottomTrailing) {
                        PracticeTipCard(target: tab.focused?.target)
                    }
            } else {
                StartView(window: window, theme: theme)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .safeAreaBar(edge: .top) {
            VStack(spacing: 0) {
                if !tabsInToolbar && !window.workspace.tabs.isEmpty {
                    TabStrip(window: window)
                }
                if window.showingFind, let session {
                    FindBar(window: window, session: session, theme: theme)
                        .id(session.id)
                }
                if !window.workspace.tabs.isEmpty {
                    Rectangle()
                        .fill(Color(theme.separator))
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            if let session {
                BottomBar(session: session, onAssistant: { window.perform(.assistant) })
                    .id(session.id)
            }
        }
        // Still the window's name for the system, but not shown where the tabs say it.
        .navigationTitle(session?.title ?? AppInfo.name)
        .navigationSubtitle(tabsInToolbar ? "" : session?.controller.terminalTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        // The sidebar beside it has the app's name already.
        .toolbar(removing: !isPhone && window.workspace.tabs.isEmpty ? .title : nil)
        .toolbar { bar(session: session) }
        // An alert rather than a popover, so that Cancel is always there.
        .alert(
            window.pendingClose?.title ?? "", isPresented: closeAsked, presenting: window.pendingClose
        ) { pending in
            Button("Close", role: .destructive) { window.performClose(pending.request) }
                .accessibilityIdentifier("confirm-close")
            Button("Cancel", role: .cancel) { window.refocus() }
        } message: { pending in
            Text(pending.message)
        }
    }

    @ToolbarContentBuilder private func bar(session: PaneSession?) -> some ToolbarContent {
        if tabsInToolbar {
            ToolbarItem(placement: .principal) {
                TabStrip(window: window, isInToolbar: true)
                    .frame(width: max(160, width - toolbarReserve), height: 44)
            }
            // The tabs have their own glass.
            .sharedBackgroundVisibility(.hidden)
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if !isPhone && sizeClass == .regular {
                SplitMenu(window: window)
            }
            Button("Find", systemImage: "magnifyingglass") { window.showingFind.toggle() }
                .disabled(session == nil)
                .accessibilityIdentifier("find")
            // The suggestion bar has the same button.
            if !model.settings.suggestionBarEnabled || session == nil {
                Button("Command Assistant", systemImage: "sparkles") { window.perform(.assistant) }
                    .accessibilityIdentifier("assistant")
            }
            moreMenu(session: session)
        }
    }

    private func moreMenu(session: PaneSession?) -> some View {
        Menu("More", systemImage: "ellipsis") {
            Menu("New Tab") { NewTabMenu(window: window) }
            if !isPhone {
                Button("New Window", systemImage: "macwindow.badge.plus") { openWindow(id: "main") }
            }
            Button("Reopen Closed Tab", systemImage: "arrow.uturn.backward") {
                window.perform(.reopenClosedTab)
            }
            .disabled(!window.workspace.canReopenClosedTab)
            if (window.workspace.selected?.root.panes.count ?? 0) > 1 {
                Button("Next Pane") {
                    window.workspace.cyclePane(by: 1)
                    window.refocus()
                }
                if !isPhone && sizeClass == .regular {
                    Button(window.workspace.selected?.zoomedPane == nil ? "Enlarge Pane" : "Show All Panes") {
                        window.perform(.enlargePane)
                    }
                }
            }
            Button("Close Pane") { window.closeFocusedPane() }
                .disabled(session == nil)
            Button("Close Tab") { window.closeSelectedTab() }
                .disabled(session == nil)
            Button("Clear", systemImage: "eraser") {
                session?.clear()
                window.refocus()
            }
            .disabled(session == nil)
            Button("Reconnect", systemImage: "arrow.clockwise") {
                session?.connect()
                window.refocus()
            }
            .disabled(session == nil || session?.controller.state.isActive == true)
            Button("Disconnect", systemImage: "xmark.circle") {
                session?.controller.disconnect()
                window.refocus()
            }
            .disabled(session?.controller.state.isActive != true)
            Divider()
            Button("App Settings", systemImage: "gearshape") { window.showingSettings = true }
            Button("Help", systemImage: "questionmark.circle") { window.showingHelp = true }
            Button("Keyboard Shortcuts", systemImage: "keyboard") { window.showingShortcuts = true }
        }
        .accessibilityIdentifier("more")
    }

    private var closeAsked: Binding<Bool> {
        Binding(get: { window.pendingClose != nil }, set: { if !$0 { window.pendingClose = nil } })
    }
}

/// Shown when the window has no tabs.
private struct StartView: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let theme: AppTheme
    @ScaledMetric private var badgeSize = 24.0

    /// The computers last used here first, then the rest.
    private var computers: [HostProfile] {
        let recent = window.workspace.recentHosts.compactMap { model.host($0) }
        return recent + model.hosts.filter { host in !recent.contains { $0.id == host.id } }
    }

    var body: some View {
        let computers = self.computers
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "terminal")
                    .font(.system(size: 56))
                    .foregroundStyle(Color(theme.secondaryText))
                    .accessibilityHidden(true)
                Text(computers.isEmpty ? "No computers yet" : "No open sessions")
                    .font(.title2.bold())
                Text(computers.isEmpty
                     ? "Add a computer to connect to, or try the practice shell, which works offline."
                     : "Pick a computer to connect to.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color(theme.secondaryText))
                // One main action: the last computer, or adding the first.
                if let main = computers.first {
                    computerButton(main)
                        .buttonStyle(.glassProminent)
                    ForEach(computers.dropFirst()) { host in
                        computerButton(host)
                            .buttonStyle(.glass)
                    }
                    Button("Add a Computer") { window.editingHost = .empty }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("start-add-host")
                } else {
                    Button {
                        window.editingHost = .empty
                    } label: {
                        ProminentLabel("Add a Computer")
                    }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("start-add-host")
                }
                Button("Try the Practice Shell") { window.open(.practice) }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("open-practice")
            }
            .padding(24)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .foregroundStyle(Color(theme.foreground))
        }
        .defaultScrollAnchor(.center)
        .environment(\.appTheme, theme)
    }

    private func computerButton(_ host: HostProfile) -> some View {
        let isMain = host.id == computers.first?.id
        return Button {
            window.open(.host(host.id))
        } label: {
            HStack(spacing: 8) {
                HostBadge(target: .host(host.id), title: host.displayName, size: badgeSize)
                Text(host.displayName)
                    .foregroundStyle(Color(isMain ? theme.onAccent : theme.text))
            }
        }
        .accessibilityIdentifier("start-host-\(host.displayName)")
    }
}

extension HostProfile {
    /// The starting point of the "add host" form.
    static var empty: HostProfile {
        HostProfile(name: "", hostname: "", username: "")
    }
}
