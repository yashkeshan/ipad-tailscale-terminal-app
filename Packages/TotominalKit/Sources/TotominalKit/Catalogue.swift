import Foundation

/// What a command's next argument is.
public enum ArgumentKind: String, Codable, Sendable {
    case none, path, directory, gitBranch, command
}

/// A command or subcommand in the bundled catalogue.
public struct CommandSpec: Decodable, Sendable {
    public var description: String
    public var subcommands: [String: CommandSpec]
    public var options: [String: String]
    public var argument: ArgumentKind?

    private enum CodingKeys: String, CodingKey {
        case description = "d", subcommands = "s", options = "o", argument = "a"
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        description = try c.decode(String.self, forKey: .description)
        subcommands = try c.decodeIfPresent([String: CommandSpec].self, forKey: .subcommands) ?? [:]
        options = try c.decodeIfPresent([String: String].self, forKey: .options) ?? [:]
        argument = try c.decodeIfPresent(ArgumentKind.self, forKey: .argument)
    }
}

public struct Catalogue: Sendable {
    public var commands: [String: CommandSpec]

    public init(commands: [String: CommandSpec]) {
        self.commands = commands
    }

    public static let bundled: Catalogue = {
        guard let url = Bundle.module.url(forResource: "catalogue", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let commands = try? JSONDecoder().decode([String: CommandSpec].self, from: data)
        else { return Catalogue(commands: [:]) }
        return Catalogue(commands: commands)
    }()
}
