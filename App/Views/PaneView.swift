import TotominalKit
import SwiftUI
import UIKit

struct PaneView: View {
    @Environment(AppModel.self) private var model
    let window: WindowState
    let pane: Pane
    let session: PaneSession
    let theme: AppTheme
    let isFocused: Bool
    /// The pane's place among the tab's panes, from 0.
    let number: Int
    let width: CGFloat
    let showsHeader: Bool
    let isEnlarged: Bool
    #if DEBUG
    @State private var transcript = ""
    @Environment(\.colorScheme) private var colorScheme
    #endif

    private var isModalOpen: Bool {
        window.hasModal || session.needsPassword || !model.settings.hasSeenOnboarding
    }

    var body: some View {
        VStack(spacing: 0) {
            if showsHeader {
                PaneHeader(
                    window: window, pane: pane, session: session, theme: theme, number: number, width: width,
                    isFocused: isFocused, isEnlarged: isEnlarged)
                    // Its buttons reach a little over the terminal's inset.
                    .zIndex(1)
            }
            terminal
        }
    }

    private var terminal: some View {
        TerminalHost(
            session: session, theme: theme, fontSize: model.settings.fontSize,
            cursor: model.settings.cursorShape, isFocused: isFocused && !isModalOpen,
            onFocus: { [window, pane] in
                if window.workspace.focusedPane?.id != pane.id { window.workspace.focus(pane: pane.id) }
            }, onShortcut: { [weak window] command in
                window?.perform(command)
            })
            // With the container's own 4 pt this insets the text by 8.
            .padding(.vertical, 4)
            // Text is never drawn over glass or material.
            .background(Color(theme.background))
            .overlay(alignment: .bottom) {
                ConnectionOverlay(window: window, pane: pane, session: session, theme: theme)
            }
            .onChange(of: session.controller.outputRevision, initial: true) {
                #if DEBUG
                // Only the UI tests read this copy of the screen.
                if UITestSupport.isActive { transcript = session.visibleText }
                #endif
                session.updateGhost()
            }
            .onChange(of: session.controller.ghost) { session.updateGhost() }
            .onChange(of: session.scrollRevision) {
                #if DEBUG
                if UITestSupport.isActive { transcript = session.visibleText }
                #endif
                session.updateGhost()
            }
            .overlay(alignment: .topLeading) { testProbes }
            .alert("Paste this?", isPresented: pasteBinding) {
                Button("Paste") { session.paste(session.pendingPaste ?? "") }
                Button("Cancel", role: .cancel) { session.pendingPaste = nil }
            } message: {
                Text("It has more than one line or hidden characters, so it may run commands at once:\n\n"
                     + BannerLinks.displayText(String((session.pendingPaste ?? "").prefix(600))))
            }
    }

    private var pasteBinding: Binding<Bool> {
        Binding(get: { session.pendingPaste != nil }, set: { if !$0 { session.pendingPaste = nil } })
    }

    /// Text copies of the screen for the UI tests. Absent from release builds.
    @ViewBuilder private var testProbes: some View {
        #if DEBUG
        if UITestSupport.isActive {
            VStack(spacing: 0) {
                probe(transcript, "transcript")
                probe("ghost:" + session.controller.ghost, "ghost")
                probe(colorScheme == .dark ? "scheme:dark" : "scheme:light", "scheme")
                probe("clipboard:" + (TestLog.shared.clipboard ?? ""), "clipboard")
                probe(TestLog.shared.summary, "keys")
            }
            .allowsHitTesting(false)
            if isFocused {
                // Lets screenshots show the terminal without the on-screen keyboard.
                Button("Hide keyboard") { _ = session.view.resignFirstResponder() }
                    .font(.system(size: 6))
                    .opacity(0.02)
                    .frame(width: 12, height: 12)
                    .clipped()
                    .offset(y: 8)
                    .accessibilityIdentifier("test-hide-keyboard")
            }
        }
        #endif
    }

    #if DEBUG
    private func probe(_ text: String, _ name: String) -> some View {
        Text(text)
            .accessibilityIdentifier(isFocused ? name : "\(name)-unfocused")
            .frame(width: 1, height: 1)
            .clipped()
            .opacity(0.02)
    }
    #endif
}
