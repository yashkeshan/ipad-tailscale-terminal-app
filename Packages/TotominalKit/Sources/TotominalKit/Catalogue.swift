import Foundation

/// What a command's next argument is.
public enum ArgumentKind: String, Codable, Sendable {
    case none, path, directory, gitBranch, command
}

/// A command or subcommand in the bundled catalogue.
public struct CommandSpec: Decodable, Sendable {
    /// Words that usually follow a command, offered before the rest.
    public struct Usual: Decodable, Sendable {
        public var text: String
        public var description: String

        private enum CodingKeys: String, CodingKey {
            case text = "t", description = "d"
        }
    }

    public var description: String
    public var subcommands: [String: CommandSpec]
    public var options: [String: String]
    public var argument: ArgumentKind?
    public var usual: [Usual]
    /// An AI tool: something to talk to, or that runs models.
    public var isAITool: Bool
    /// Offered only on a computer that has it, because most don't.
    public var onlyWhenFound: Bool

    private enum CodingKeys: String, CodingKey {
        case description = "d", subcommands = "s", options = "o", argument = "a"
        case usual = "u", kind = "k", onlyWhenFound = "f"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = try c.decode(String.self, forKey: .description)
        subcommands = try c.decodeIfPresent([String: CommandSpec].self, forKey: .subcommands) ?? [:]
        options = try c.decodeIfPresent([String: String].self, forKey: .options) ?? [:]
        argument = try c.decodeIfPresent(ArgumentKind.self, forKey: .argument)
        usual = try c.decodeIfPresent([Usual].self, forKey: .usual) ?? []
        isAITool = try c.decodeIfPresent(String.self, forKey: .kind) == "ai"
        onlyWhenFound = try c.decodeIfPresent(Bool.self, forKey: .onlyWhenFound) ?? false
    }
}

public struct Catalogue: Sendable {
    public var commands: [String: CommandSpec]

    public init(commands: [String: CommandSpec]) {
        self.commands = commands
    }

    /// The AI tools, best known first and then by name.
    public var aiTools: [(name: String, spec: CommandSpec)] {
        let order = CompletionEngine.commonWords
        return commands.filter { $0.value.isAITool }.map { ($0.key, $0.value) }.sorted {
            let a = order.firstIndex(of: $0.name) ?? order.count, b = order.firstIndex(of: $1.name) ?? order.count
            return a != b ? a < b : $0.name < $1.name
        }
    }

    /// Tools that change which command is right, for the on-device model. Only names from this
    /// list are given to it, never everything a computer has.
    private static let telling = [
        "apt", "brew", "conda", "dnf", "docker", "git", "kubectl", "npm", "nvidia-smi", "pacman", "podman", "systemctl",
        "tmux", "uv",
    ]

    public func tellingTools(in context: RemoteContext) -> [String] {
        (aiTools.map(\.name) + Self.telling).filter { context.has($0) == true }
    }

    public static let bundled: Catalogue = {
        guard let url = Bundle.module.url(forResource: "catalogue", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let commands = try? JSONDecoder().decode([String: CommandSpec].self, from: data)
        else { return Catalogue(commands: [:]) }
        return Catalogue(commands: commands)
    }()
}
