import Foundation
import FoundationModels

enum AssistantAvailability: Equatable {
    case available
    /// Why not, in one sentence.
    case unavailable(String)
}

/// What turns a description into commands. A protocol, so that UI tests can stand in a fake.
/// Its answers are untrusted: they pass through `AssistantFilter` before anyone sees them.
protocol CommandModel: Sendable {
    var availability: AssistantAvailability { get }
    /// `tools` are the well-known ones that the computer is known to have.
    func answers(to question: String, folder: String?, system: String?, tools: [String]) async throws
        -> [(command: String, explanation: String)]
}

@Generable
struct GeneratedCommand {
    @Guide(description: "One shell command on a single line, with no prompt sign and no code fence")
    var command: String
    @Guide(description: "What the command does, in one short sentence")
    var explanation: String
}

@Generable
struct GeneratedCommands {
    @Guide(description: "Up to three commands that do what was asked, the best first")
    var commands: [GeneratedCommand]
}

/// Apple's model on this device only, never a server, so that nothing typed leaves it.
struct AppleIntelligenceModel: CommandModel {
    private static let instructions = """
        You suggest shell commands for someone using an SSH terminal. Answer with up to three \
        commands that do what is asked, each on one line, with a one sentence explanation. \
        The commands run in the current folder, so write "." for it, never a path to it. \
        Prefer short, common commands that only read. Never include passwords or keys. If no \
        command fits, give none. If tools are listed as installed, use those where they fit, \
        and never one that would have to be installed first unless that is what was asked.
        Commands that work well for some tasks:
        Largest files: du -ah . | sort -rh | head -n 10
        Files changed today: find . -type f -mtime -1
        Search inside files: grep -rn "text" .
        Free disk space: df -h
        What uses a port: lsof -i :8080
        Busiest programs: ps aux | sort -nrk 3 | head -n 10
        Follow a log: tail -f app.log
        Graphics card: nvidia-smi
        Local AI models: ollama list
        """

    var availability: AssistantAvailability {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale.current)
                ? .available : .unavailable("Apple Intelligence doesn't support this device's language yet.")
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible:
                return .unavailable("This device doesn't support Apple Intelligence.")
            case .appleIntelligenceNotEnabled:
                return .unavailable("Apple Intelligence is turned off. You can turn it on in the Settings app.")
            case .modelNotReady:
                return .unavailable("Apple Intelligence is still downloading. Try again later.")
            @unknown default:
                return .unavailable("Apple Intelligence isn't available right now.")
            }
        }
    }

    /// A new session each time, so that one question never carries into the next.
    func answers(to question: String, folder: String?, system: String?, tools: [String]) async throws
        -> [(command: String, explanation: String)]
    {
        var prompt = "Task: \(question.prefix(500))"
        if let folder { prompt += "\nThe shell is already in a folder named \"\(folder)\"." }
        if let system { prompt += "\nSystem: \(system)" }
        if !tools.isEmpty { prompt += "\nInstalled: \(tools.joined(separator: ", "))" }
        let session = LanguageModelSession(instructions: Self.instructions)
        let response = try await session.respond(
            to: prompt, generating: GeneratedCommands.self, options: GenerationOptions(temperature: 0.2))
        return response.content.commands.map { ($0.command, $0.explanation) }
    }
}

@MainActor
enum CommandModels {
    static var current: any CommandModel {
        #if DEBUG
        if let fake = UITestSupport.commandModel { return fake }
        #endif
        return AppleIntelligenceModel()
    }
}
