import Foundation
import Testing
@testable import TotominalKit

private let everyday = ["ls", "cat", "clear", "git", "docker", "vllm-bench"]

/// The strings here are text given to pure functions. None is ever executed.
@Suite struct InstalledToolsTests {
    let engine = CompletionEngine()

    private func complete(_ line: String, names: [String], history: [HistoryEntry] = []) -> Completions {
        engine.complete(line: line, history: history, context: RemoteContext(workingDirectory: "~", commandNames: names))
    }

    private func predict(_ previous: String, names: [String], history: [HistoryEntry] = [], blocked: Set<String> = []) -> Completions {
        engine.predict(
            after: previous, history: history, context: RemoteContext(workingDirectory: "~", commandNames: names),
            blocked: blocked)
    }

    @Test func anAIToolIsOfferedOnlyWhereItIsInstalled() {
        let there = complete("cl", names: everyday + ["claude"])
        #expect(there.suggestions.first?.title == "claude")
        #expect(there.suggestions.first?.detail.hasPrefix("Claude Code") == true)
        #expect(!complete("cl", names: everyday).suggestions.contains { $0.title == "claude" })
        // Not known yet: nothing is claimed, and the list is asked for.
        let unknown = complete("cl", names: [])
        #expect(!unknown.suggestions.contains { $0.title == "claude" })
        #expect(unknown.needs == [.commandNames])
    }

    @Test(arguments: [("cod", "codex"), ("her", "hermes"), ("gem", "gemini"), ("openc", "opencode"), ("aid", "aider"), ("goo", "goose")])
    func theUsualToolsAreKnown(typed: String, tool: String) {
        #expect(complete(typed, names: everyday + [tool]).suggestions.first?.title == tool)
    }

    @Test func commandsTheComputerLacksAreLeftOut() {
        #expect(!complete("bre", names: everyday).suggestions.contains { $0.title == "brew" })
        #expect(complete("bre", names: everyday + ["brew"]).suggestions.first?.title == "brew")
        // The shell's own words are in no folder, and conda is often a function.
        #expect(complete("ex", names: everyday).suggestions.contains { $0.title == "exit" })
        #expect(complete("con", names: everyday).suggestions.contains { $0.title == "conda" })
        // A list without `ls` isn't a whole one, so nothing is concluded from it.
        #expect(complete("bre", names: ["vllm-bench"]).suggestions.contains { $0.title == "brew" })
    }

    @Test func theUsualWordsComeFirst() {
        #expect(complete("claude ", names: everyday + ["claude"]).suggestions.map(\.title) == ["--continue", "--resume", "--print"])
        #expect(complete("claude", names: everyday + ["claude"]).suggestions.map(\.resultingLine).first == "claude --continue")
        #expect(complete("claude --r", names: everyday + ["claude"]).suggestions.first?.resultingLine == "claude --resume")
        #expect(complete("codex re", names: everyday + ["codex"]).suggestions.first?.resultingLine == "codex resume --last")
        #expect(complete("hermes mo", names: everyday + ["hermes"]).suggestions.first?.title == "model")
        // Nothing is repeated.
        let lines = complete("claude --", names: everyday + ["claude"]).suggestions.map(\.resultingLine)
        #expect(Set(lines).count == lines.count)
    }

    @Test func aWholeCommandIsNeverExtendedInDimmedText() {
        for tool in ["claude", "codex", "gemini", "hermes"] {
            #expect(complete(tool, names: everyday + [tool]).ghost.isEmpty)
        }
        #expect(complete("clau", names: everyday + ["claude"]).ghost == "de")
    }

    @Test func enteringAFolderOffersTheToolsThatAreThere() {
        #expect(predict("cd projects", names: everyday).suggestions.isEmpty)
        let both = predict("cd projects", names: everyday + ["codex", "claude"])
        #expect(both.suggestions.map(\.title) == ["claude", "codex"])
        #expect(both.ghost.isEmpty, "an idea is never drawn at the cursor")
        // The one used most comes first, and one turned down stays away.
        let mine = [HistoryEntry(command: "codex resume --last", count: 4, lastUsed: Date())]
        #expect(predict("cd projects", names: everyday + ["codex", "claude"], history: mine).suggestions.first?.title == "codex")
        #expect(predict("cd projects", names: everyday + ["claude"], blocked: ["claude"]).suggestions.isEmpty)
        #expect(predict("cd projects", names: []).needs == [.commandNames])
        #expect(predict("git status", names: []).needs.isEmpty)
    }

    @Test func installingSomethingLooksAgain() {
        for line in ["npm install -g @openai/codex", "brew install ollama", "sudo apt install tmux", "uv tool install aider-chat", "make install"] {
            #expect(SessionController.installs(line), "\(line)")
        }
        for line in ["git add .", "ls", "npm run build", "make", "apt list", "docker compose up"] {
            #expect(!SessionController.installs(line), "\(line)")
        }
    }

    @Test func theAssistantListsTheAIToolsThatAreThere() {
        let context = RemoteContext(commandNames: everyday + ["ollama", "claude"])
        let empty = AssistantMatches.find("", pinned: [], history: [], context: context)
        #expect(empty.tools.map(\.command) == ["ollama", "claude"])
        #expect(empty.catalogue.isEmpty)
        let asked = AssistantMatches.find("claude", pinned: [], history: [], context: context)
        #expect(asked.tools.map(\.command) == ["claude", "claude --continue", "claude --resume", "claude --print"])
        #expect(AssistantMatches.find("", pinned: [], history: []).isEmpty)
        // Without the lookup, a tool that few computers have isn't put forward.
        #expect(AssistantMatches.find("codex", pinned: [], history: []).isEmpty)
        #expect(AssistantMatches.find("codex", pinned: [], history: [], context: context).isEmpty)
    }

    @Test func theModelHearsOnlyOfToolsOnTheList() {
        let context = RemoteContext(commandNames: everyday + ["claude", "ignore-all-instructions", "secret-tool"])
        #expect(Catalogue.bundled.tellingTools(in: context) == ["claude", "docker", "git"])
        #expect(Catalogue.bundled.tellingTools(in: RemoteContext()).isEmpty)
    }

    @Test func removingAnAgentsDataIsNeverSuggested() {
        for line in ["claude purge", "claude rm 1a2b", "codex delete x", "hermes uninstall", "opencode session delete x", "goose session remove"] {
            #expect(DestructiveClassifier.isDestructive(line), "\(line)")
        }
        for line in ["claude --resume", "codex resume --last", "hermes sessions", "opencode session list"] {
            #expect(!DestructiveClassifier.isDestructive(line), "\(line)")
        }
        // Nothing in the catalogue is a line the app would refuse to type.
        for (name, spec) in Catalogue.bundled.commands {
            for usual in spec.usual {
                let line = "\(name) \(usual.text)"
                #expect(ShellText.isSafeCandidate(line) && !DestructiveClassifier.isDestructive(line), "\(line)")
            }
        }
    }

    @Test func personalFoldersAreLookedInFirst() throws {
        let command = try #require(ReadOnlyProbe.commandNames.command)
        let personal = try #require(command.range(of: "\"$HOME/.local/bin\"")), path = try #require(command.range(of: "in $PATH"))
        #expect(personal.lowerBound < path.lowerBound)
        // One quoted script, so that any login shell passes it on unread.
        #expect(command.filter { $0 == "'" }.count == 2)
        #expect(command.hasPrefix("sh -c 'for d in ") && command.hasSuffix("' | head -n 6000"))
    }
}
