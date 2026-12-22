import TotominalKit
import SwiftUI

struct HostListView: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let showDetail: () -> Void
    @Environment(\.appTheme) private var theme
    @State private var deleting: HostProfile?

    var body: some View {
        List {
            Section("Hosts") {
                ForEach(model.hosts) { host in
                    Button {
                        window.open(.host(host.id))
                        showDetail()
                    } label: {
                        VStack(alignment: .leading) {
                            Text(host.displayName)
                            Text(host.address).font(.caption).foregroundStyle(Color(theme.secondaryText))
                        }
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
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
                Button("Add Host", systemImage: "plus") { window.editingHost = .empty }
                    .accessibilityIdentifier("add-host")
            }
            .themedRows()
            Section("Try it") {
                Button("Practice Shell", systemImage: "sparkles") {
                    window.open(.practice)
                    showDetail()
                }
                .accessibilityIdentifier("sidebar-practice")
            }
            .themedRows()
        }
        .themedPage()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("host-list")
        .navigationTitle(AppInfo.name)
        .toolbar {
            ToolbarItemGroup {
                Button("Keys", systemImage: "key") { window.showingKeys = true }
                    .accessibilityIdentifier("keys")
                Button("Settings", systemImage: "gearshape") { window.showingSettings = true }
                    .accessibilityIdentifier("settings")
            }
        }
        .confirmationDialog(
            "Delete \(deleting?.displayName ?? "host")?", isPresented: Binding(
                get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
            titleVisibility: .visible, presenting: deleting
        ) { host in
            Button("Delete Host", role: .destructive) { model.delete(host) }
        } message: { _ in
            Text("Its saved password and command history are removed too.")
        }
    }
}
