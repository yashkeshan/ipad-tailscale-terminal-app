import Foundation
import FoundationModels
import TotominalKit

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
    @Guide(description: "The complete shell command on a single line, with no prompt sign, code fence or full stop")
    var command: String
    @Guide(description: "What the command does, in one short sentence")
    var explanation: String
}

/// Apple's model on this device only, never a server, so that nothing typed leaves it.
struct AppleIntelligenceModel: CommandModel {
    // One command, because this model's second answer to a question is wrong as often as right.
    // It writes into a quoted text, which a double quote in the command would end early.
    private static let instructions = """
        You turn a request into the one shell command that is usual for it, for someone using \
        an SSH terminal, and explain it in one short sentence. The command does exactly what \
        the request says and nothing else, with the names that are in the request. It is \
        complete, on one line, and does not end with a full stop. It runs in the current folder. \
        Never use double quotes, only single quotes. Never delete, stop or overwrite anything \
        unless that is the request. Never include passwords or keys. The explanation says what \
        the command shows or does, in plain words.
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
        let question = String(question.prefix(500))
        let prompt = Self.prompt(question, folder: folder, system: system, tools: tools)
        // The likeliest words first. If they lead nowhere, one more try with a little chance in it.
        if let answer = try? await answer(to: prompt, Self.likeliest),
           !AssistantFilter.offered([answer], folder: folder, question: question).isEmpty {
            return [answer]
        }
        try Task.checkCancellation()
        return [try await answer(to: prompt, GenerationOptions(temperature: 0.4, maximumResponseTokens: 300))]
    }

    static let likeliest = GenerationOptions(sampling: .greedy, maximumResponseTokens: 300)

    static func prompt(_ question: String, folder: String?, system: String?, tools: [String]) -> String {
        var prompt = ""
        let examples = AssistantExamples.nearest(to: question, system: system, tools: tools)
        if !examples.isEmpty {
            prompt += "Commands that are right for similar requests:\n"
            for example in examples { prompt += "\(example.request): \(example.command)\n" }
            prompt += "\n"
        }
        if let system { prompt += "System: \(system)\n" }
        // A small model puts whatever it is told into the answer, so only what the question is about.
        let asked = question.lowercased()
        if let folder, asked.contains(folder.lowercased()) {
            prompt += "The shell is already in the folder named '\(folder)'.\n"
        }
        let named = tools.filter { asked.contains($0) }
        if !named.isEmpty { prompt += "Installed: \(named.joined(separator: ", "))\n" }
        return prompt + "Request: \(question)"
    }

    func answer(to prompt: String, _ options: GenerationOptions) async throws
        -> (command: String, explanation: String)
    {
        let session = LanguageModelSession(instructions: Self.instructions)
        let answer = try await session.respond(to: prompt, generating: GeneratedCommand.self, options: options).content
        return (answer.command, answer.explanation)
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
