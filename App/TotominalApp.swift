import SwiftUI

@main
struct TotominalApp: App {
    @State private var model = AppModel()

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
