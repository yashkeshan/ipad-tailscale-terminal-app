import TotominalKit
import SwiftUI

/// The sidebar: what is open, the saved computers, and the practice shell, keys and settings.
struct HostListView: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let showDetail: () -> Void
    @Environment(\.appTheme) private var theme
    @State private var deleting: HostProfile?

    var body: some View {
        let open = window.workspace.allPanes
        List {
            if !open.isEmpty {
                Section("Open") {
                    ForEach(Array(open.enumerated()), id: \.element.id) { index, pane in
                        openRow(pane, index: index)
                    }
                }
            }
            Section("Computers") {
                ForEach(model.hosts) { host in
                    hostRow(host)
                }
                if model.hosts.isEmpty {
                    Text("No computers yet.")
                        .foregroundStyle(Color(theme.secondaryText))
                }
                addButtons
            }
            .modifier(SidebarRow())
        }
        .modifier(SidebarPage())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("host-list")
        .safeAreaBar(edge: .bottom) { bottomBar }
        .navigationTitle(AppInfo.name)
        .confirmationDialog(
            "Delete \(deleting?.displayName ?? "computer")?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { host in
            Button("Delete Computer", role: .destructive) { model.delete(host) }
        } message: { _ in
            Text("Its saved password and command history are removed too.")
        }
    }

    // MARK: Open sessions

    private func openRow(_ pane: Pane, index: Int) -> some View {
        let title = model.title(of: pane.target)
        let controller = model.session(for: pane).controller
        let focused = window.workspace.focusedPane?.id == pane.id
        var words: [String] = []
        if let path = controller.workingDirectory { words.append(RemoteFolder.abbreviated(path)) }
        var failed = false
        switch controller.state {
        case .connecting, .verifyingHost, .authenticating: words.append("Connecting")
        case .connected: if controller.isBusy { words.append("running") }
        case .disconnected(let reason):
            failed = reason.isFailure
            words.append(failed ? "Not connected" : "Ended")
        case .idle: words.append("Not connected")
        }
        return Button {
            window.workspace.focus(pane: pane.id)
            showDetail()
        } label: {
            row(target: pane.target, title: title, detail: words.joined(separator: " · "), failed: failed)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(focused ? .isSelected : [])
        .accessibilityIdentifier("open-session-\(index)")
        .modifier(SidebarRow(isCurrent: focused))
    }

    // MARK: Computers

    private func hostRow(_ host: HostProfile) -> some View {
        let failed = model.failedHosts.contains(host.id)
        return Button {
            window.open(.host(host.id))
            showDetail()
        } label: {
            row(
                target: .host(host.id), title: host.displayName,
                detail: failed ? "Last try failed" : host.address, failed: failed)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("host-\(host.displayName)")
        .contextMenu {
            Button("Edit", systemImage: "pencil") { window.editingHost = host }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = host }
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = host }
            Button("Edit", systemImage: "pencil") { window.editingHost = host }
        }
    }

    private func row(target: PaneTarget, title: String, detail: String, failed: Bool) -> some View {
        HStack(spacing: 12) {
            HostBadge(target: target, title: title, size: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(title).lineLimit(1)
                if !detail.isEmpty {
                    Text(detail).font(.caption).foregroundStyle(Color(theme.secondaryText)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if failed {
                Image(systemName: "exclamationmark")
                    .font(.body.bold())
                    .foregroundStyle(Color(theme.danger))
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// With nothing saved yet, adding a computer is the one thing to do here.
    @ViewBuilder private var addButtons: some View {
        if model.hosts.isEmpty {
            Button {
                window.editingHost = .empty
            } label: {
                ProminentLabel("Add a computer").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.glassProminent)
            .accessibilityIdentifier("add-host")
        } else {
            Button("Add a computer", systemImage: "plus") { window.editingHost = .empty }
                .frame(minHeight: 44)
                .accessibilityIdentifier("add-host")
        }
        Button("Guided setup", systemImage: "questionmark.circle") { window.showingSetup = true }
            .frame(minHeight: 44)
            .accessibilityIdentifier("guided-setup")
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Button {
                window.open(.practice)
                showDetail()
            } label: {
                Label("Practice", systemImage: "graduationcap")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("sidebar-practice")
            Spacer()
            barButton("Keys", "key", id: "keys") { window.showingKeys = true }
            barButton("Settings", "gearshape", id: "settings") { window.showingSettings = true }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
    }

    private func barButton(_ title: String, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

@MainActor private var isPhone: Bool { UIDevice.current.userInterfaceIdiom == .phone }

/// Cards on a phone. A sidebar marks only the row you are in, as system apps do.
private struct SidebarRow: ViewModifier {
    @Environment(\.appTheme) private var theme
    var isCurrent = false

    func body(content: Content) -> some View {
        if isPhone {
            content.listRowBackground(Color(isCurrent ? theme.accent : theme.surface).opacity(isCurrent ? 0.2 : 1))
        } else {
            content
                .listRowSeparator(.hidden)
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(theme.accent).opacity(isCurrent ? 0.2 : 0)))
        }
    }
}

/// Beside a terminal, the sidebar has its own shade and an edge.
private struct SidebarPage: ViewModifier {
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        if isPhone {
            content.themedPage()
        } else {
            content
                .scrollContentBackground(.hidden)
                .background(Color(theme.surface).ignoresSafeArea())
                .foregroundStyle(Color(theme.text))
                .overlay(alignment: .trailing) {
                    Rectangle()
                        .fill(Color(theme.separator))
                        .frame(width: 1)
                        .ignoresSafeArea()
                        .accessibilityHidden(true)
                }
        }
    }
}
