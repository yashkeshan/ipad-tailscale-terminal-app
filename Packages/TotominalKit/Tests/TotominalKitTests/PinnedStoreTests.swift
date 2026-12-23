import Foundation
import Testing
@testable import TotominalKit

/// The destructive lines here are only text for the classifier; nothing runs them.
@Suite struct PinnedStoreTests {
    private func temporary() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("pinned-\(UUID().uuidString)").appendingPathComponent("pinned.json")
    }

    @Test func pinsAreKeptAcrossLaunchesAndCanBeRemoved() {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = PinnedStore(url: url)
        #expect(store.pin("du -sh .  ") == nil)
        #expect(store.pin("git status") == nil)
        #expect(store.pin("du -sh .") == nil)
        #expect(store.commands.map(\.command) == ["du -sh .", "git status"])
        let again = PinnedStore(url: url)
        #expect(again.commands == store.commands)
        #expect(again.unpin("du -sh .") == nil)
        #expect(PinnedStore(url: url).commands.map(\.command) == ["git status"])
    }

    @Test func secretsUnsafeAndDestructiveLinesAreRefused() {
        let store = PinnedStore()
        #expect(store.pin("export TOKEN=abc") == .secret)
        #expect(store.pin("ls\npwd") == .unsafe)
        #expect(store.pin("echo \u{202E}x") == .unsafe)
        #expect(store.pin(" ls") == .unsafe)
        #expect(store.pin("") == .unsafe)
        #expect(store.pin("rm -rf build") == .destructive)
        #expect(store.commands.isEmpty)
    }

    @Test func thereIsALimit() {
        let store = PinnedStore()
        for number in 0..<PinnedStore.maximum { #expect(store.pin("echo \(number)") == nil) }
        #expect(store.pin("echo more") == .full)
        #expect(store.pin("echo 0") == nil)
    }

    @Test func anEditedFileIsCheckedAgain() throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try JSONFile<Entries<PinnedCommand>>(url: url).save(Entries([
            PinnedCommand(command: "rm -rf build"), PinnedCommand(command: "ls\npwd"),
            PinnedCommand(command: "pwd"), PinnedCommand(command: "pwd"),
        ]))
        #expect(PinnedStore(url: url).commands.map(\.command) == ["pwd"])
    }

    @Test func aFileThatCannotBeReadIsNotOverwritten() throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        // A directory where the file should be stands in for a file that can't be read.
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let store = PinnedStore(url: url)
        #expect(store.isUnreadable)
        #expect(store.pin("pwd") == .notSaved)
        #expect(store.commands.isEmpty)
    }
}
