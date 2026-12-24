import Foundation
import Testing
@testable import TotominalKit

/// The destructive lines here are only text for the classifier; nothing runs them.
@Suite struct AssistantFilterTests {
    private func offered(_ command: String) -> OfferedCommand? {
        AssistantFilter.offered([(command: command, explanation: "Does it")]).first
    }

    @Test func anOrdinaryCommandIsOffered() {
        #expect(offered("du -sh .") == OfferedCommand(command: "du -sh .", explanation: "Does it"))
        #expect(offered("  ls -la \n")?.command == "ls -la")
    }

    @Test(arguments: [
        "ls\npwd", "ls\r\npwd", "echo a\u{2028}pwd", "ls\tx", "ls\u{1b}[2J", "ls\u{0}", "ls\u{7f}",
        "echo \u{202E}cba", "echo \u{2066}x", "echo \u{061C}x", "ec\u{200B}ho", "ec\u{200D}ho", "ec\u{2060}ho",
        "echo\u{a0}x", "", "   ", "$ ", "# only a comment", "```\nls\npwd\n```",
    ])
    func linesThatCouldHideSomethingAreDropped(_ command: String) {
        #expect(offered(command) == nil)
    }

    @Test(arguments: [
        "export API_KEY=abc123", "curl -H 'Authorization: Bearer abcdefghij' https://example.com",
        "mysql -u root -phunter2", "git clone https://me:hunter2@example.com/x.git",
    ])
    func secretsAreDropped(_ command: String) {
        #expect(offered(command) == nil)
    }

    @Test func destructiveLinesAreKeptToCopyWithAReason() {
        #expect(offered("rm -rf build")?.warning == "It deletes files. You can only copy it.")
        #expect(offered("sudo reboot")?.warning?.hasPrefix("It shuts down") == true)
        #expect(offered("pkill node")?.warning?.hasPrefix("It stops running programs") == true)
        #expect(offered("git reset --hard")?.warning?.hasPrefix("It can throw away Git") == true)
        #expect(offered("docker system prune")?.warning?.hasPrefix("It can delete data") == true)
        #expect(offered("git status")?.warning == nil)
    }

    @Test func longLinesAreDroppedNotShortened() {
        let limit = AssistantFilter.maximumCommandLength
        #expect(offered("echo " + String(repeating: "a", count: limit - 5))?.command.count == limit)
        #expect(offered("echo " + String(repeating: "a", count: limit - 4)) == nil)
    }

    @Test(arguments: [
        ("```\nls -la\n```", "ls -la"), ("```bash\nls -la\n```", "ls -la"), ("```ls -la```", "ls -la"),
        ("`ls -la`", "ls -la"), ("$ ls -la", "ls -la"), ("`$ ls -la`", "ls -la"), ("$ $ ls", "ls"),
        // Backticks and dollars that are part of the command stay.
        ("echo `date`", "echo `date`"), ("`date` && `pwd`", "`date` && `pwd`"), ("$HOME/bin/x", "$HOME/bin/x"),
    ])
    func wrappingIsRemoved(_ raw: String, _ expected: String) {
        #expect(offered(raw)?.command == expected)
    }

    @Test(arguments: ["find . -type f -exec ls -l {} \";", "echo 'hi", "ls |", "make &&", "ls \\"])
    func unfinishedLinesAreDropped(_ command: String) {
        #expect(offered(command) == nil)
    }

    @Test(arguments: ["find . -exec ls -l {} \\;", "echo \"it's\"", "du -ah . | sort -rh | head -n 10", "npm start &"])
    func finishedLinesStay(_ command: String) {
        #expect(offered(command)?.command == command)
    }

    /// The model is told only the folder's name and sometimes makes a path out of it.
    @Test(arguments: [
        ("du -sh /spinner", "du -sh ."), ("find /spinner -type f", "find . -type f"),
        ("ls -l \"/spinner\"", "ls -l \".\""), ("ls /spinner/src | wc -l", "ls ./src | wc -l"),
        ("ls /spinners", "ls /spinners"), ("ls ~/projects/spinner", "ls ~/projects/spinner"),
        ("ls /srv/spinner", "ls /srv/spinner"), ("rm -rf /spinner", "rm -rf /spinner"),
    ])
    func aGuessedPathToTheCurrentFolderBecomesADot(_ raw: String, _ expected: String) {
        let answers = [(command: raw, explanation: "")]
        #expect(AssistantFilter.offered(answers, folder: "spinner").first?.command == expected)
        #expect(AssistantFilter.offered(answers).first?.command == raw)
    }

    @Test(arguments: [
        ("uptime.", "uptime"), ("tail -f app.log.", "tail -f app.log"), ("du -sh .", "du -sh ."), ("ls ..", "ls .."),
        ("find . -name *.py", "find . -name '*.py'"), ("find . -name '*.py'", "find . -name '*.py'"),
        ("grep -rn --include=*.py x .", "grep -rn --include='*.py' x ."),
        ("mv '*.jpg' images/", "mv *.jpg images/"), ("ls \"*.png\"", "ls *.png"), ("mv 'my file' x", "mv 'my file' x"),
        ("kill $(lsof -i :3000)", "kill $(lsof -ti :3000)"), ("kill $(lsof -ti :3000)", "kill $(lsof -ti :3000)"),
        ("cp -R . backup", "cp -R . ../backup"), ("cp -R . ../backup", "cp -R . ../backup"), ("cp -R . /srv/b", "cp -R . /srv/b"),
        ("watch -n 1 tail -f app.log", "tail -f app.log"), ("watch -n 1 nvidia-smi", "watch -n 1 nvidia-smi"),
        // A line that can destroy something is never improved.
        ("find . -name *.log -delete", "find . -name *.log -delete"),
    ])
    func smallSlipsArePutRight(_ raw: String, _ expected: String) {
        #expect(offered(raw)?.command == expected)
    }

    @Test(arguments: [
        "grep -rn", "grep -c", "find . -name", "find . -type f -exec grep -l", "docker logs", "docker logs -f", "docker top",
        "ollama run", "ollama restart", "ollama chat qwen3", "tail -n 50", "head -n 10", "wc -l", "cat", "mv old.txt", "mkdir",
        "none", "None", "jef --check-status", "q", "chat-with-model gemma",
    ])
    func commandsThatCannotWorkAreDropped(_ command: String) {
        #expect(offered(command) == nil)
    }

    @Test(arguments: [
        "grep --help", "ps aux | grep python", "ls | wc -l", "ls | head -n 5", "find . -type d -empty", "docker ps",
        "docker logs -f web", "ollama list", "ollama run gemma3", "history | tail -n 20", "find . -name '*.txt' | xargs rm -i",
        "docker stop $(docker ps -q)", "sed -n '10,20p' notes.txt", "sort -u names.txt", "sort -t , -k 2 data.csv",
        "for f in *.txt; do echo $f; done", "./run.sh", "/usr/local/bin/tool.sh -v", "sudo systemctl restart nginx", "FOO=1 make",
    ])
    func commandsThatWorkStay(_ command: String) {
        #expect(offered(command)?.command == command)
    }

    @Test func destructiveLinesAreOfferedOnlyWhenAskedFor() {
        func offered(_ command: String, for question: String) -> OfferedCommand? {
            AssistantFilter.offered([(command: command, explanation: "")], question: question).first
        }
        #expect(offered("find . -type f -exec rm {} +", for: "find duplicate files") == nil)
        #expect(offered("git reset --hard", for: "show my last commit") == nil)
        #expect(offered("kill $(lsof -ti :8080)", for: "which process uses port 8080") == nil)
        #expect(offered("rsync -av --delete a/ b/", for: "copy a to b") == nil)
        #expect(offered("find . -name '*.log' -delete", for: "Delete all log files")?.warning != nil)
        #expect(offered("git restore .", for: "undo my changes")?.warning != nil)
        #expect(offered("kill $(lsof -ti :8080)", for: "stop the process on port 8080") != nil)
        #expect(offered("ls -la", for: "find duplicate files") != nil)
    }

    @Test func duplicatesAreOfferedOnceAndAtMostThree() {
        let answers = ["ls", "$ ls", "`ls`", "pwd", "bad\nline", "date", "uname"].map { (command: $0, explanation: "") }
        #expect(AssistantFilter.offered(answers).map(\.command) == ["ls", "pwd", "date"])
    }

    @Test func explanationsBecomeOnePlainLine() {
        let raw = "Lists\nthe\u{202E} files\u{1b}[31m   here "
        #expect(AssistantFilter.offered([(command: "ls", explanation: raw)])[0].explanation == "Lists the files [31m here")
        let long = AssistantFilter.plainText(String(repeating: "word ", count: 100), limit: 20)
        #expect(long.count == 20 && long.hasSuffix("…"))
    }

    @Test func matchesComeFromPinsHistoryAndTheCatalogue() {
        let now = Date()
        let history = [
            HistoryEntry(command: "du -sh data", count: 3, lastUsed: now),
            HistoryEntry(command: "du -sh .", count: 1, lastUsed: now),
            HistoryEntry(command: "echo hello", count: 9, lastUsed: now),
            HistoryEntry(command: "git status", count: 2, lastUsed: now),
        ]
        let found = AssistantMatches.find("du", pinned: ["du -sh .", "pwd"], history: history, now: now)
        #expect(found.pinned.map(\.command) == ["du -sh ."])
        #expect(found.history.map(\.command) == ["du -sh data"])
        #expect(found.history[0].explanation == "Used 3 times")
        #expect(found.catalogue.contains { $0.command == "du" })

        let empty = AssistantMatches.find("", pinned: ["pwd"], history: history, now: now)
        #expect(empty.pinned.map(\.command) == ["pwd"])
        #expect(empty.history.first?.command == "echo hello")
        #expect(empty.catalogue.isEmpty)

        let git = AssistantMatches.find("GIT status", pinned: [], history: [], now: now)
        #expect(git.catalogue.first?.command == "git status")
        #expect(AssistantMatches.find("zzqqxx", pinned: ["pwd"], history: history, now: now).isEmpty)
    }

    @Test func foldersAreShownShortAndSentShorter() {
        #expect(RemoteFolder.abbreviated("/home/me/projects/top") == "~/projects/top")
        #expect(RemoteFolder.abbreviated("/Users/me") == "~")
        #expect(RemoteFolder.abbreviated("/root/x") == "~/x")
        #expect(RemoteFolder.abbreviated("/etc/nginx") == "/etc/nginx")
        #expect(RemoteFolder.promptName("/home/me/projects/top") == "top")
        #expect(RemoteFolder.promptName("/home/me") == nil)
        #expect(RemoteFolder.promptName("/") == nil)
        #expect(RemoteFolder.promptName("/tmp/token=abc") == nil)
        #expect(RemoteFolder.promptName(nil) == nil)
        #expect(RemoteFolder.systemFamily("/Users/me/x") == "macOS")
        #expect(RemoteFolder.systemFamily("/home/me") == "Linux")
        #expect(RemoteFolder.systemFamily("/srv") == nil)
    }
}
