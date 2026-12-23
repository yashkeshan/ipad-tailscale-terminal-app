import SwiftUI

@main
struct TotominalApp: App {
    @State private var model: AppModel

    init() {
        let model = AppModel()
        _model = State(initialValue: model)
        // Before any window, so that an intent on a cold launch finds the computers.
        IntentRouter.shared.model = model
        PracticeTips.configure()
        SiriSharing.refresh(model)
    }

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView()
                .environment(model)
        }
        .commands {
            AppCommands(model: model)
        }
    }
}
