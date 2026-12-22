import TotominalKit
import SwiftUI

struct PaneView: View {
    @Environment(AppModel.self) private var model
    let session: PaneSession
    let theme: AppTheme
    var isFocused = true
    @State private var transcript = ""

    var body: some View {
        TerminalHost(
            session: session, theme: theme, fontSize: model.settings.fontSize,
            cursor: model.settings.cursorShape, isFocused: isFocused)
            // Text is never drawn over glass or material.
            .background(Color(theme.background))
            .onChange(of: session.controller.outputRevision, initial: true) {
                transcript = session.visibleText
            }
            .overlay(alignment: .topLeading) {
                #if DEBUG
                if UITestSupport.isActive {
                    Text(transcript)
                        .accessibilityIdentifier("transcript")
                        .frame(width: 1, height: 1)
                        .clipped()
                        .opacity(0.02)
                        .allowsHitTesting(false)
                }
                #endif
            }
    }
}
