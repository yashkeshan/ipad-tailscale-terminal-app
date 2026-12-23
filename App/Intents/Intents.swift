import AppIntents

// None of these runs a command. They open the app, and at most type one at the prompt.

struct ConnectIntent: OpenIntent {
    static let title: LocalizedStringResource = "Connect to Computer"
    static let description: IntentDescription? = IntentDescription("Opens Totominal and connects to one of your computers.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Computer")
    var target: HostEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Connect to \(\.$target)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        IntentRouter.shared.submit(.connect(target.id))
        return .result()
    }
}

struct OpenPracticeShellIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Practice Shell"
    static let description: IntentDescription? = IntentDescription("Opens the simulated shell, which runs on this device.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @MainActor func perform() async throws -> some IntentResult {
        IntentRouter.shared.submit(.practice)
        return .result()
    }
}

struct SuggestCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Suggest a Command"
    static let description: IntentDescription? = IntentDescription("Opens the command assistant with your words filled in.")
    static let supportedModes: IntentModes = .foreground(.immediate)

    @Parameter(title: "What you want to do", requestValueDialog: "What do you want to do?")
    var words: String

    @MainActor func perform() async throws -> some IntentResult {
        IntentRouter.shared.submit(.suggest(String(words.prefix(500))))
        return .result()
    }
}

struct TypePinnedCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Type Pinned Command"
    static let description: IntentDescription? = IntentDescription(
        "Connects to a computer and types a pinned command at the prompt. You press Return to run it.")
    static let supportedModes: IntentModes = .foreground(.immediate)
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Command")
    var command: PinnedCommandEntity

    @Parameter(title: "Computer")
    var computer: HostEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Type \(\.$command) on \(\.$computer)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        IntentRouter.shared.submit(.typePinned(command: command.id, host: computer.id))
        return .result()
    }
}

struct TotominalShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ConnectIntent(),
            phrases: [
                "Connect to \(\.$target) in \(.applicationName)",
                "Connect to a computer in \(.applicationName)",
            ],
            shortTitle: "Connect", systemImageName: "terminal")
        AppShortcut(
            intent: OpenPracticeShellIntent(),
            phrases: ["Open the practice shell in \(.applicationName)"],
            shortTitle: "Practice Shell", systemImageName: "graduationcap")
        AppShortcut(
            intent: SuggestCommandIntent(),
            phrases: ["Suggest a command in \(.applicationName)", "Ask \(.applicationName) for a command"],
            shortTitle: "Suggest a Command", systemImageName: "text.magnifyingglass")
        AppShortcut(
            intent: TypePinnedCommandIntent(),
            phrases: [
                "Type a pinned command in \(.applicationName)",
                "Type a pinned command on \(\.$computer) in \(.applicationName)",
            ],
            shortTitle: "Type Pinned Command", systemImageName: "pin")
    }
}
