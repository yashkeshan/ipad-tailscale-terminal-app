import TotominalKit
import SwiftUI

/// The sidebar: what is open, the saved computers and the practice shell, with keys, help and
/// settings at the foot.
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
                Section {
                    ForEach(Array(open.enumerated()), id: \.element.id) { index, pane in
                        openRow(pane, index: index)
                    }
                } header: {
                    GroupTitle("Open")
                }
            }
            Section {
                ForEach(model.hosts) { host in
                    hostRow(host)
                }
                addRow
            } header: {
                GroupTitle("Computers")
            }
            .modifier(SidebarRow())
            Section {
                practiceRow
            } header: {
                GroupTitle("Try things out")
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

    /// The same guide as everywhere else. Its first page also offers the plain form.
    private var addRow: some View {
        Button {
            window.showingSetup = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "plus")
                    .font(.system(size: 14, weight: .bold))
                    .frame(width: 28, height: 28)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color(theme.accent), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                    .accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text("Add a computer")
                    if model.hosts.isEmpty {
                        Text("Your Mac, PC or server, step by step")
                            .font(.caption)
                            .foregroundStyle(Color(theme.secondaryText))
                    }
                }
            }
            .accentText()
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("add-host")
    }

    private var practiceRow: some View {
        Button {
            window.open(.practice)
            showDetail()
        } label: {
            row(target: .practice, title: "Practice shell", detail: "Runs on this device, nothing is real", failed: false)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("sidebar-practice")
    }

    private var bottomBar: some View {
        HStack(spacing: 0) {
            barButton("Keys", "key", id: "keys") { window.showingKeys = true }
            barButton("Help", "questionmark.circle", id: "sidebar-help") { window.showingHelp = true }
            barButton("Settings", "gearshape", id: "settings") { window.showingSettings = true }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    /// Named, because a symbol alone leaves people guessing.
    private func barButton(_ title: String, _ symbol: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.system(size: 18))
                Text(title).font(.caption2.weight(.medium))
            }
            .accentText()
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// Cards on a page of its own. A sidebar marks only the row you are in, as system apps do.
private struct SidebarRow: ViewModifier {
    @Environment(\.appTheme) private var theme
    @Environment(\.isRoomy) private var isSidebar
    var isCurrent = false

    func body(content: Content) -> some View {
        if isSidebar {
            content
                .listRowSeparator(.hidden)
                .listRowBackground(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color(theme.accent).opacity(isCurrent ? 0.2 : 0)))
        } else {
            content.listRowBackground(Color(isCurrent ? theme.accent : theme.surface).opacity(isCurrent ? 0.2 : 1))
        }
    }
}

/// Beside a terminal, the sidebar has its own shade and an edge.
private struct SidebarPage: ViewModifier {
    @Environment(\.appTheme) private var theme
    @Environment(\.isRoomy) private var isSidebar

    func body(content: Content) -> some View {
        if !isSidebar {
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
