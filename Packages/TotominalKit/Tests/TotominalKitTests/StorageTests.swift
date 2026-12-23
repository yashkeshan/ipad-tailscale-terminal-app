import Foundation
import SwiftTerm
import Testing
@testable import TotominalKit

/// A directory where a file should be stands in for a file that exists but can't be read.
/// It works as root and on every platform, where file permissions would not.
private struct Folder {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("storage-\(UUID().uuidString)")

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func block(_ name: String) throws {
        try FileManager.default.createDirectory(at: url.appendingPathComponent(name), withIntermediateDirectories: true)
    }

    func unblock(_ name: String, with contents: String) throws {
        try FileManager.default.removeItem(at: url.appendingPathComponent(name))
        try Data(contents.utf8).write(to: url.appendingPathComponent(name))
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}

@Suite struct StorageTests {
    @Test func aMissingFileIsNotAnUnreadableOne() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let file = JSONFile<[String]>(url: folder.url.appendingPathComponent("a.json"))
        #expect(file.load() == nil)
        #expect(!file.isUnreadable)
        try file.save(["x"])
        #expect(file.load() == ["x"])
    }

    @Test func anUnreadableFileIsNeverOverwritten() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.block("a.json")
        let file = JSONFile<[String]>(url: folder.url.appendingPathComponent("a.json"))
        #expect(file.load() == nil)
        #expect(file.isUnreadable)
        #expect(throws: JSONFileError.self) { try file.save([]) }
        // Readable again, but not yet loaded: still protected.
        try folder.unblock("a.json", with: #"["kept"]"#)
        #expect(throws: JSONFileError.self) { try file.save([]) }
        #expect(file.load() == ["kept"])
        try file.save(["new"])
        #expect(file.load() == ["new"])
    }

    @Test func unreadableHostKeysBlockInsteadOfAsking() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.block("known.json")
        let hosts = KnownHosts(url: folder.url.appendingPathComponent("known.json"))
        let key = try SSHKeyMaterial.generateEd25519().publicKeyLine()
        #expect(hosts.verdict(host: "a", port: 22, publicKey: key) == .unavailable)
        hosts.trust(host: "b", port: 22, publicKey: key)
        try folder.unblock("known.json", with: "{\"[a]:22\": \"\(key)\"}")
        #expect(hosts.verdict(host: "a", port: 22, publicKey: key) == .trusted)
        #expect(hosts.all.count == 2)
    }

    @Test func unreadableHistoryIsKept() throws {
        let folder = try Folder()
        defer { folder.remove() }
        try folder.block("history.json")
        let url = folder.url.appendingPathComponent("history.json")
        let store = HistoryStore(url: url)
        store.record("pwd", host: "a")
        try folder.unblock("history.json", with: #"{"a":[{"command":"ls","count":3,"lastUsed":0}]}"#)
        store.reloadIfUnreadable()
        #expect(store.entries(host: "a").map(\.command).sorted() == ["ls", "pwd"])
        #expect(HistoryStore(url: url).entries(host: "a").count == 2)
    }

    @Test func freshInstallIsDecidedByWhichFilesExist() throws {
        let folder = try Folder()
        defer { folder.remove() }
        #expect(InstallMarker.claimFreshInstall(folder: folder.url, dataFiles: ["hosts.json"]))
        #expect(!InstallMarker.claimFreshInstall(folder: folder.url, dataFiles: ["hosts.json"]))
        // Data without a marker, even unreadable data, is not a fresh install.
        let other = try Folder()
        defer { other.remove() }
        try other.block("hosts.json")
        #expect(!InstallMarker.claimFreshInstall(folder: other.url, dataFiles: ["hosts.json"]))
    }

    @Test func aServerCannotMakeTheTerminalReadLocalFiles() throws {
        final class Replies: TerminalDelegate {
            var text = ""
            func send(source: Terminal, data: ArraySlice<UInt8>) { text += String(decoding: data, as: UTF8.self) }
        }
        let secret = FileManager.default.temporaryDirectory.appendingPathComponent("tty-graphics-protocol-\(UUID().uuidString)")
        try Data(repeating: 255, count: 4).write(to: secret)
        defer { try? FileManager.default.removeItem(at: secret) }
        let path = Data(secret.path.utf8).base64EncodedString()
        for medium in ["f", "t", "s"] {
            let replies = Replies()
            let terminal = Terminal(delegate: replies, options: TerminalDefaults.options)
            terminal.feed(text: "\u{1b}_Ga=q,i=7,t=\(medium),f=32,s=1,v=1;\(path)\u{1b}\\")
            #expect(replies.text.contains("EINVAL"), "medium \(medium): \(replies.text.debugDescription)")
            #expect(!replies.text.contains(";OK"))
        }
        #expect(FileManager.default.fileExists(atPath: secret.path), "a temporary file request must not delete it either")
    }

    @Test func aServerCannotReachTheClipboardByTheNewerProtocol() {
        final class Replies: TerminalDelegate {
            var text = ""
            var asked = false
            func send(source: Terminal, data: ArraySlice<UInt8>) { text += String(decoding: data, as: UTF8.self) }
            func kittyClipboardRequestPermission(
                source: Terminal, request: KittyClipboardPermissionRequest,
                completion: @escaping @Sendable (KittyClipboardPermissionResult) -> Void
            ) -> Bool {
                asked = true
                return false
            }
        }
        #expect(TerminalDefaults.options.kittyClipboardPolicy.isEmpty)
        let replies = Replies()
        let terminal = Terminal(delegate: replies, options: TerminalDefaults.options)
        let text = Data("text/plain".utf8).base64EncodedString()
        terminal.feed(text: "\u{1b}]5522;type=read;\(text)\u{1b}\\")
        #expect(!replies.asked, "it is refused before anyone is asked")
        #expect(!replies.text.contains("status=OK") && !replies.text.contains("status=DATA"))
    }
}
