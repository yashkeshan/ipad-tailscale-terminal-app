import TotominalKit
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.colorScheme) private var colorScheme
    @State private var session: PaneSession?

    var body: some View {
        let theme = model.theme(systemScheme: colorScheme)
        ZStack {
            Color(theme.background).ignoresSafeArea()
            if let session {
                PaneView(session: session, theme: theme)
            }
        }
        .tint(Color(theme.accent))
        .task {
            guard session == nil else { return }
            let new = model.makePracticeSession()
            session = new
            new.connect()
        }
    }
}
