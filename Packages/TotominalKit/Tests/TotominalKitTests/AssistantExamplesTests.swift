import Foundation
import Testing
@testable import TotominalKit

@Suite struct AssistantExamplesTests {
    private func best(_ question: String, _ system: String? = "Linux", _ tools: [String] = []) -> String? {
        AssistantExamples.nearest(to: question, system: system, tools: tools).last?.command
    }

    @Test func everyExampleWouldBeOfferedAsItIs() {
        #expect(AssistantExamples.all.count > 100)
        for example in AssistantExamples.all {
            let offered = AssistantFilter.offered([(command: example.command, explanation: "")]).first
            #expect(offered?.command == example.command, "\(example.request)")
            // A double quote would end the text the model writes the command into.
            #expect(!example.command.contains("\""), "\(example.request)")
            #expect(example.system.map(["Linux", "macOS"].contains) != false, "\(example.request)")
        }
    }

    @Test func destructiveExamplesAreFoundByAskingForThem() {
        for example in AssistantExamples.all where AssistantFilter.isDestructive(example.command) {
            #expect(AssistantFilter.asksToDestroy(example.request), "\(example.request)")
        }
    }

    @Test(arguments: [
        ("find the biggest files here", "find . -type f -exec du -h {} + | sort -rh | head -n 10"),
        ("Find the largest files here", "find . -type f -exec du -h {} + | sort -rh | head -n 10"),
        ("See what uses the most memory", "ps aux | sort -nrk 4 | head -n 10"),
        ("Follow a log file", "tail -f app.log"),
        ("how much disk space is left", "df -h ."),
        ("undo my last commit but keep the changes", "git reset --soft HEAD~1"),
    ])
    func aQuestionFindsTheRightCommand(_ question: String, _ command: String) {
        #expect(best(question) == command)
    }

    @Test func theSystemAndTheToolsDecide() {
        #expect(best("show my ip address", "Linux") == "hostname -I")
        #expect(best("show my ip address", "macOS") == "ipconfig getifaddr en0")
        #expect(best("show my ip address", nil) == "hostname -I")
        #expect(best("chat with gemma", "Linux", ["ollama"]) == "ollama run gemma3")
        #expect(best("chat with gemma", "Linux", [])?.hasPrefix("ollama") != true)
        #expect(best("install a program", "Linux", ["apt"]) == "sudo apt install htop")
    }

    @Test func nothingDestructiveIsShownForAHarmlessQuestion() {
        for question in ["which process uses port 8080", "show my last commit", "how big are these files", "list ai models"] {
            for example in AssistantExamples.nearest(to: question, system: "Linux", tools: ["ollama", "docker"]) {
                #expect(!AssistantFilter.isDestructive(example.command), "\(question): \(example.command)")
            }
        }
    }

    @Test func aFewAtMostAndNoneForSomethingElse() {
        #expect(AssistantExamples.nearest(to: "show all files in this folder", system: "Linux", tools: []).count <= 5)
        #expect(AssistantExamples.nearest(to: "zzqqxx", system: "Linux", tools: []).isEmpty)
        #expect(AssistantExamples.nearest(to: "", system: nil, tools: []).isEmpty)
    }

    @Test func wordsLoseTheirEndings() {
        #expect(AssistantExamples.words("Running files, using directories!") == ["run", "fil", "us", "directory"])
    }
}
