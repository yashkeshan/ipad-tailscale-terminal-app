import TotominalKit
import SwiftUI

/// The name of a pane and what can be done with it. Shown only when a tab has several panes.
struct PaneHeader: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let pane: Pane
    let session: PaneSession
    let theme: AppTheme
    /// The pane's place among the tab's panes, from 0.
    let number: Int
    let width: CGFloat
    let isFocused: Bool
    let isEnlarged: Bool
    @ScaledMetric(relativeTo: .subheadline) private var height = 32.0
    @ScaledMetric(relativeTo: .subheadline) private var badgeSize = 20.0

    /// Below this the folder and the enlarge button would leave no room for the name.
    private var isNarrow: Bool { width < 280 }

    var body: some View {
        // The folder and whether a program runs arrive with output.
        let _ = session.controller.outputRevision
        HStack(spacing: 0) {
            summary
            menu
            if !isNarrow {
                button(
                    isEnlarged ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: isEnlarged ? "Show all panes" : "Enlarge \(name)", id: "pane-enlarge-\(number)"
                ) {
                    window.toggleZoom(pane: pane.id)
                }
            }
            button("xmark", label: "Close pane \(name)", id: "pane-close-\(number)") {
                window.close(pane: pane.id)
            }
        }
        .padding(.leading, 12)
        // Keeps the close button clear of the divider's touch area.
        .padding(.trailing, 16)
        .frame(height: height)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .foregroundStyle(Color(isFocused ? theme.text : theme.secondaryText))
        .background(Color(theme.background))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(isFocused ? theme.accent : theme.separator))
                .frame(height: isFocused ? 2 : 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pane-header-\(number)")
    }

    private var name: String { model.title(of: pane.target) }

    private var summary: some View {
        let folder = session.controller.workingDirectory ?? ""
        let status = PaneStatus(session, isFocused: isFocused)
        return HStack(spacing: 8) {
            HostBadge(target: pane.target, title: name, size: badgeSize)
            Text(name)
                .font(.subheadline.weight(isFocused ? .semibold : .regular))
                .lineLimit(1)
                .layoutPriority(1)
            if !isNarrow {
                Text(folder)
                    .font(.caption)
                    .foregroundStyle(Color(theme.secondaryText))
                    .lineLimit(1)
                    .truncationMode(.head)
            }
            if status == .failed {
                Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Color(theme.danger))
            }
            if let words = status.words {
                Text(words)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(status == .failed ? theme.danger : theme.secondaryText))
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture {
            window.workspace.focus(pane: pane.id)
            window.refocus()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            ["Pane \(number + 1)", name, folder, status.words ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(isFocused ? [.isButton, .isSelected] : .isButton)
    }

    private var menu: some View {
        Menu {
            Button("Split Right", systemImage: "rectangle.split.2x1") { window.split(.horizontal, from: pane.id) }
                .disabled(!window.canSplit(.horizontal, pane: pane.id))
            Button("Split Down", systemImage: "rectangle.split.1x2") { window.split(.vertical, from: pane.id) }
                .disabled(!window.canSplit(.vertical, pane: pane.id))
            Button("Swap with Next", systemImage: "arrow.left.arrow.right") { window.swapWithNext(pane.id) }
            Button("Move to New Tab", systemImage: "plus.square.on.square") { window.moveToNewTab(pane.id) }
            if isNarrow {
                Button(isEnlarged ? "Show All Panes" : "Enlarge Pane",
                       systemImage: "arrow.up.left.and.arrow.down.right") {
                    window.toggleZoom(pane: pane.id)
                }
            }
            if session.controller.state.isActive {
                Button("Disconnect", systemImage: "xmark.circle") {
                    session.controller.disconnect()
                    window.refocus()
                }
            } else {
                Button("Reconnect", systemImage: "arrow.clockwise") {
                    session.connect()
                    window.refocus()
                }
            }
            Divider()
            Button("Close Pane", systemImage: "xmark", role: .destructive) { window.close(pane: pane.id) }
        } label: {
            icon("ellipsis")
        }
        .accessibilityLabel("Pane menu, \(name)")
        .accessibilityIdentifier("pane-menu-\(number)")
    }

    private func button(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { icon(symbol) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
    }

    /// 44 pt to touch, in a header that is drawn lower than that.
    private func icon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.subheadline)
            .foregroundStyle(Color(isFocused ? theme.text : theme.secondaryText))
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}
