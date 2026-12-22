import TotominalKit
import SwiftUI
import UIKit

struct WorkspaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openWindow) private var openWindow
    let window: WindowState

    private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

    var body: some View {
        let session = window.focusedSession
        let theme = model.theme(for: window.workspace.focusedPane?.target, systemScheme: colorScheme)
        ZStack {
            Color(theme.background).ignoresSafeArea()
            if let tab = window.workspace.selected {
                PaneArea(window: window, tab: tab, chromeTheme: theme)
            } else {
                StartView(window: window, theme: theme)
            }
        }
        .safeAreaBar(edge: .top) {
            VStack(spacing: 0) {
                if !window.workspace.tabs.isEmpty {
                    TabStrip(window: window)
                }
                if window.showingFind, let session {
                    FindBar(window: window, session: session, theme: theme)
                        .id(session.id)
                }
            }
        }
        .safeAreaBar(edge: .bottom) {
            if let session {
                BottomBar(session: session)
                    .id(session.id)
            }
        }
        .navigationTitle(session?.title ?? AppInfo.name)
        .navigationSubtitle(session?.controller.terminalTitle ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if !isPhone && sizeClass == .regular {
                    Button("Split Right", systemImage: "rectangle.split.2x1") { window.split(.horizontal) }
                        .disabled(!window.canSplit)
                        .accessibilityIdentifier("split-right")
                    Button("Split Down", systemImage: "rectangle.split.1x2") { window.split(.vertical) }
                        .disabled(!window.canSplit)
                        .accessibilityIdentifier("split-down")
                }
                Button("Find", systemImage: "magnifyingglass") { window.showingFind.toggle() }
                    .disabled(session == nil)
                    .accessibilityIdentifier("find")
                Menu("More", systemImage: "ellipsis") {
                    Menu("New Tab") { NewTabMenu(window: window) }
                    if !isPhone {
                        Button("New Window", systemImage: "macwindow.badge.plus") { openWindow(id: "main") }
                    }
                    if (window.workspace.selected?.root.panes.count ?? 0) > 1 {
                        Button("Next Pane") { window.workspace.cyclePane(by: 1) }
                    }
                    Button("Close Pane") { window.closeFocusedPane() }
                        .disabled(session == nil)
                    Button("Clear", systemImage: "eraser") { session?.clear() }
                        .disabled(session == nil)
                    Button("Reconnect", systemImage: "arrow.clockwise") { session?.connect() }
                        .disabled(session == nil || session?.controller.state.isActive == true)
                    Button("Disconnect", systemImage: "xmark.circle") { session?.controller.disconnect() }
                        .disabled(session?.controller.state.isActive != true)
                    Divider()
                    Button("App Settings", systemImage: "gearshape") { window.showingSettings = true }
                    Button("Help", systemImage: "questionmark.circle") { window.showingHelp = true }
                    Button("Keyboard Shortcuts", systemImage: "keyboard") { window.showingShortcuts = true }
                }
                .accessibilityIdentifier("more")
            }
        }
    }
}

/// Shown when the window has no tabs.
private struct StartView: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let theme: AppTheme

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image(systemName: "terminal")
                    .font(.system(size: 56))
                    .foregroundStyle(Color(theme.accent))
                    .accessibilityHidden(true)
                Text("No open sessions")
                    .font(.title2.bold())
                Text("Pick a host from the list, add one, or try the offline practice shell.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(Color(theme.foreground).opacity(0.8))
                ForEach(model.hosts) { host in
                    Button(host.displayName, systemImage: "terminal") { window.open(.host(host.id)) }
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("start-host-\(host.displayName)")
                }
                Button {
                    window.open(.practice)
                } label: {
                    ProminentLabel("Try the Practice Shell")
                }
                    .buttonStyle(.glassProminent)
                    .accessibilityIdentifier("open-practice")
                Button("Add Host") { window.editingHost = .empty }
                    .buttonStyle(.glass)
                    .accessibilityIdentifier("start-add-host")
            }
            .padding(32)
            .frame(maxWidth: 520)
            .frame(maxWidth: .infinity)
            .foregroundStyle(Color(theme.foreground))
        }
        .defaultScrollAnchor(.center)
    }
}

extension HostProfile {
    /// The starting point of the "add host" form.
    static var empty: HostProfile {
        HostProfile(name: "", hostname: "", username: "")
    }
}
