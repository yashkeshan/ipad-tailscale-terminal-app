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
            Menu("New Tab", systemImage: "plus.square.on.square") { NewTabMenu(window: window) }
            if !isPhone {
                Button("New Window", systemImage: "macwindow.badge.plus") { openWindow(id: "main") }
            }
            Button("Reopen Closed Tab", systemImage: "arrow.uturn.backward") {
                window.perform(.reopenClosedTab)
            }
            .disabled(!window.workspace.canReopenClosedTab)
            Divider()
            if (window.workspace.selected?.root.panes.count ?? 0) > 1 {
                Button("Next Pane", systemImage: "arrow.right.square") {
                    window.workspace.cyclePane(by: 1)
                    window.refocus()
                }
                if !isPhone && sizeClass == .regular {
                    Button(
                        window.workspace.selected?.zoomedPane == nil ? "Enlarge Pane" : "Show All Panes",
                        systemImage: "arrow.up.left.and.arrow.down.right"
                    ) {
                        window.perform(.enlargePane)
                    }
                }
            }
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
            Button("Close Pane", systemImage: "xmark") { window.closeFocusedPane() }
                .disabled(session == nil)
            Button("Close Tab", systemImage: "xmark.square") { window.closeSelectedTab() }
                .disabled(session == nil)
            Divider()
            Button("Add a Computer…", systemImage: "desktopcomputer") { window.showingSetup = true }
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
    @ScaledMetric private var badgeSize = 28.0

    /// The computers last used here first, then the rest.
    private var computers: [HostProfile] {
        let recent = window.workspace.recentHosts.compactMap { model.host($0) }
        return recent + model.hosts.filter { host in !recent.contains { $0.id == host.id } }
    }

    var body: some View {
        let computers = self.computers
        ScrollView {
            VStack(spacing: 16) {
                AppMark(size: 80)
                VStack(spacing: 6) {
                    Text(computers.isEmpty ? "Connect your first computer" : "Where to?")
                        .font(.title2.bold())
                    Text(computers.isEmpty
                         ? "Add your Mac, PC or server step by step, or try the practice shell, which works offline."
                         : "Pick a computer to connect to.")
                        .multilineTextAlignment(.center)
                        .foregroundStyle(Color(theme.secondaryText))
                }
                .padding(.bottom, 8)
                // One main action: the last computer, or adding the first.
                if let main = computers.first {
                    computerButton(main)
                        .buttonStyle(.glassProminent)
                    ForEach(computers.dropFirst()) { host in
                        computerButton(host)
                            .buttonStyle(.glass)
                    }
                    wide(Button { window.showingSetup = true } label: {
                        Label("Add a computer", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 32)
                    })
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("start-add-host")
                } else {
                    wide(Button { window.showingSetup = true } label: {
                        ProminentLabel("Add a computer").fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 32)
                    })
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("start-add-host")
                }
                wide(Button { window.open(.practice) } label: {
                    Label("Try the practice shell", systemImage: "graduationcap").frame(maxWidth: .infinity, minHeight: 32)
                })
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

    /// The buttons are one column of the same width.
    private func wide(_ button: some View) -> some View {
        button.frame(maxWidth: 360)
    }

    private func computerButton(_ host: HostProfile) -> some View {
        let isMain = host.id == computers.first?.id
        let ink = Color(isMain ? theme.onAccent : theme.text)
        return wide(Button {
            window.open(.host(host.id))
        } label: {
            HStack(spacing: 12) {
                HostBadge(target: .host(host.id), title: host.displayName, size: badgeSize)
                VStack(alignment: .leading, spacing: 1) {
                    Text(host.displayName).fontWeight(.semibold)
                    if host.address != host.displayName {
                        Text(host.address).font(.caption)
                    }
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "arrow.forward").font(.footnote.bold()).accessibilityHidden(true)
            }
            .foregroundStyle(ink)
            .frame(minHeight: 40)
        })
        .accessibilityIdentifier("start-host-\(host.displayName)")
    }
}

extension HostProfile {
    /// The starting point of the "add host" form.
    static var empty: HostProfile {
        HostProfile(name: "", hostname: "", username: "")
    }
}
