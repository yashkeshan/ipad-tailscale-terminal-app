import Foundation
import Testing
@testable import TotominalKit

/// Files as version 1.0 writes them, as literal text. They must keep loading.
private let hostsJSON = #"""
[{"auth":{"password":{}},"hostname":"studio.example","id":"11111111-1111-1111-1111-111111111111","name":"studio","port":22,"savePassword":true,"username":"me"},
 {"auth":{"key":{"_0":"22222222-2222-2222-2222-222222222222"}},"hostname":"100.64.0.10","id":"33333333-3333-3333-3333-333333333333","name":"spark","port":2222,"savePassword":false,"themeID":"dracula","tmuxSession":"work","username":"me"},
 {"auth":{"none":{}},"hostname":"lab.local","id":"44444444-4444-4444-4444-444444444444","name":"","port":22,"savePassword":false,"username":"me"}]
"""#

private let settingsJSON = #"""
{"allowRemoteClipboard":true,"confirmMultilinePaste":false,"cursorShape":"block","darkThemeID":"dracula","fontSize":17,"ghostTextEnabled":false,"hasSeenOnboarding":true,"keyRow":"never","lightThemeID":"totominal-dawn","matchSystemAppearance":false,"scrollbackLines":10000,"suggestionBarEnabled":false,"themeID":"nord"}
"""#

private let keysJSON = #"""
[{"id":"22222222-2222-2222-2222-222222222222","inSecureEnclave":false,"name":"ipad","publicKey":"ssh-ed25519 AAAAC3Nza ipad","type":"ssh-ed25519"}]
"""#

private let workspaceJSON = #"""
{"selectedTab":"55555555-5555-5555-5555-555555555555","tabs":[{"focusedPane":"66666666-6666-6666-6666-666666666666","id":"55555555-5555-5555-5555-555555555555","root":{"split":{"axis":"horizontal","first":{"leaf":{"_0":{"id":"66666666-6666-6666-6666-666666666666","target":{"practice":{}}}}},"id":"77777777-7777-7777-7777-777777777777","ratio":0.5,"second":{"leaf":{"_0":{"id":"88888888-8888-8888-8888-888888888888","target":{"host":{"_0":"11111111-1111-1111-1111-111111111111"}}}}}}}}]}
"""#

private struct Saved {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("compat-\(UUID().uuidString)")
    let url: URL

    init(_ contents: String, name: String = "data.json") throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
    }

    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }
    func text(_ name: String) -> String? { try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8) }
    func remove() { try? FileManager.default.removeItem(at: folder) }
}

@Suite struct CompatibilityTests {
    @Test func todaysHostsLoadAndNeedNoBackup() throws {
        let saved = try Saved(hostsJSON)
        defer { saved.remove() }
        let file = JSONFile<Entries<HostProfile>>(url: saved.url)
        let hosts = try #require(file.load()?.elements)
        #expect(hosts.map(\.name) == ["studio", "spark", ""])
        #expect(hosts[0].auth == .password && hosts[0].savePassword)
        #expect(hosts[1].port == 2222 && hosts[1].tmuxSession == "work" && hosts[1].themeID == "dracula")
        #expect(hosts[1].auth == .key(try #require(UUID(uuidString: "22222222-2222-2222-2222-222222222222"))))
        #expect(hosts[2].auth == .none)
        #expect(file.problem == nil)
        try file.save(Entries(hosts))
        #expect(saved.names == ["data.json"])
    }

    @Test func todaysSettingsKeysAndTabsLoad() throws {
        let settings = try Saved(settingsJSON)
        let keys = try Saved(keysJSON)
        let tabs = try Saved(workspaceJSON)
        defer { [settings, keys, tabs].forEach { $0.remove() } }
        let value = try #require(JSONFile<AppSettings>(url: settings.url).load())
        #expect(value.themeID == "nord" && value.fontSize == 17 && value.cursorShape == .block)
        #expect(value.keyRow == .never && value.scrollbackLines == 10000 && !value.matchSystemAppearance)
        #expect(!value.reconnectOnLaunch, "a setting added later starts off")
        let key = try #require(JSONFile<Entries<SavedKey>>(url: keys.url).load()?.elements.first)
        #expect(key.name == "ipad" && key.type == .ed25519)
        let workspaceFile = JSONFile<Workspace>(url: tabs.url)
        let workspace = try #require(workspaceFile.load())
        #expect(workspace.allPanes.count == 2 && workspace.selected != nil)
        #expect(workspaceFile.problem == nil)
    }

    @Test func whatTheAppWritesItselfIsNeverCopiedAside() throws {
        let saved = try Saved("")
        defer { saved.remove() }
        func roundTrip<T: Codable & Sendable>(_ value: T, _ name: String) throws {
            let file = JSONFile<T>(url: saved.folder.appendingPathComponent(name))
            try file.save(value)
            try file.save(try #require(file.load()))
            #expect(file.problem == nil)
            #expect(!saved.names.contains("\(name).backup"), "\(name)")
        }
        var workspace = Workspace()
        workspace.newTab(.practice)
        workspace.split(.vertical, target: .host(UUID()))
        workspace.setRatio(1.0 / 3.0, split: UUID())
        var settings = AppSettings()
        settings.fontSize = 21
        try roundTrip(workspace, "workspace.json")
        try roundTrip(settings, "settings.json")
        try roundTrip(Entries([HostProfile(name: "a", hostname: "b", username: "c", auth: .key(UUID()))]), "hosts.json")
        for offset in [0.1, 1.7, 123_456.789_012_3] {
            let entry = HistoryEntry(command: "ls", count: 2, lastUsed: Date().addingTimeInterval(offset))
            try roundTrip(["h": Entries([entry])], "history.json")
        }
    }

    @Test func missingAndUnknownFieldsDoNotLoseAHost() throws {
        let saved = try Saved(#"[{"id":"11111111-1111-1111-1111-111111111111","hostname":"h","username":"u","colour":"red"}]"#)
        defer { saved.remove() }
        let file = JSONFile<Entries<HostProfile>>(url: saved.url)
        let host = try #require(file.load()?.elements.first)
        #expect(host.port == 22 && host.auth == .password && !host.savePassword && host.name.isEmpty)
        #expect(file.problem == nil, "nothing was dropped, so there is nothing to tell")
        let original = saved.text("data.json")
        try file.save(Entries([host]))
        #expect(saved.text("data.json.backup") == original, "the unknown field is kept in a copy")
    }

    @Test func anUnknownWayToSignInNeverBecomesNone() throws {
        let saved = try Saved(#"[{"id":"11111111-1111-1111-1111-111111111111","hostname":"h","username":"u","auth":{"passkey":{}}},{"id":"33333333-3333-3333-3333-333333333333","hostname":"h","username":"u","auth":{"key":{"_0":"broken"}}}]"#)
        defer { saved.remove() }
        let hosts = try #require(JSONFile<Entries<HostProfile>>(url: saved.url).load()?.elements)
        #expect(hosts.map(\.auth) == [.password, .password])
    }

    @Test func oneBadEntryKeepsTheOthersAndTheOriginal() throws {
        let contents = #"[{"id":"11111111-1111-1111-1111-111111111111","hostname":"good","username":"u"},{"name":"no id"},7]"#
        let saved = try Saved(contents)
        defer { saved.remove() }
        let file = JSONFile<Entries<HostProfile>>(url: saved.url)
        let hosts = try #require(file.load())
        #expect(hosts.elements.map(\.hostname) == ["good"])
        #expect(file.problem == .partly)
        #expect(saved.names == ["data.json"], "nothing changes until something is saved")
        try file.save(hosts)
        try file.save(Entries([]))
        #expect(saved.text("data.json.backup") == contents, "later saves don't touch the copy")
        #expect(saved.names == ["data.json", "data.json.backup"])
    }

    @Test func aSecondBackupDoesNotReplaceTheFirst() throws {
        let saved = try Saved("[1]")
        defer { saved.remove() }
        let file = JSONFile<Entries<HostProfile>>(url: saved.url)
        try file.save(try #require(file.load()))
        try Data("[2]".utf8).write(to: saved.url)
        try file.save(try #require(file.load()))
        #expect(saved.text("data.json.backup") == "[1]")
        #expect(saved.text("data.json.backup-2") == "[2]")
    }

    @Test func unknownSettingsFallBackOneByOne() throws {
        let saved = try Saved(#"{"cursorShape":"beam","keyRow":7,"fontSize":"big","themeID":"nord","scrollbackLines":-5}"#)
        defer { saved.remove() }
        let value = try #require(JSONFile<AppSettings>(url: saved.url).load())
        #expect(value.cursorShape == .bar && value.keyRow == .automatic && value.fontSize == 14)
        #expect(value.themeID == "nord" && value.scrollbackLines == 0)
    }

    @Test func aBadTabOrHistoryEntryIsLeftOut() throws {
        let tabs = try Saved(#"{"selectedTab":"00000000-0000-0000-0000-000000000000","tabs":[{"bad":true},{"id":"55555555-5555-5555-5555-555555555555","focusedPane":"66666666-6666-6666-6666-666666666666","root":{"leaf":{"_0":{"id":"66666666-6666-6666-6666-666666666666","target":{"practice":{}}}}}}]}"#)
        let history = try Saved(#"{"practice":[{"command":"ls"},{"count":3}]}"#)
        defer { tabs.remove(); history.remove() }
        let file = JSONFile<Workspace>(url: tabs.url)
        let workspace = try #require(file.load())
        #expect(workspace.tabs.count == 1 && workspace.selected != nil && file.problem == .partly)
        let store = HistoryStore(url: history.url)
        #expect(store.entries(host: "practice").map(\.command) == ["ls"])
        #expect(store.loadProblem == .partly)
    }

    @Test func aDamagedFileIsKeptAndReportedOnce() throws {
        let saved = try Saved("{not json")
        defer { saved.remove() }
        let file = JSONFile<Entries<HostProfile>>(url: saved.url)
        #expect(file.load() == nil)
        #expect(file.problem == .damaged)
        #expect(saved.text("data.json.corrupt") == "{not json")
        // The next launch finds no file, so nothing is reported again.
        let again = JSONFile<Entries<HostProfile>>(url: saved.url)
        #expect(again.load() == nil && again.problem == nil)
    }

    @Test func damagedHostKeysRefuseUntilStartedOver() throws {
        let saved = try Saved(#"{"[a]:22":5}"#)
        defer { saved.remove() }
        let key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIA"
        for _ in 1...2 {
            let hosts = KnownHosts(url: saved.url)
            #expect(hosts.verdict(host: "a", port: 22, publicKey: key) == .damaged)
            hosts.trust(host: "a", port: 22, publicKey: key)
            #expect(hosts.verdict(host: "a", port: 22, publicKey: key) == .damaged)
        }
        let hosts = KnownHosts(url: saved.url)
        hosts.startOver()
        #expect(!hosts.isDamaged)
        if case .unknown = hosts.verdict(host: "a", port: 22, publicKey: key) {} else { Issue.record("should ask again") }
        #expect(saved.text("data.json.corrupt") == #"{"[a]:22":5}"#)
    }

    @Test func clearingHistoryRemovesItsCopiesToo() throws {
        for contents in [#"{"h":[{"command":"ls"},{"count":1}]}"#, "{damaged ls"] {
            for host in ["h", nil] as [String?] {
                let saved = try Saved(contents, name: "history.json")
                defer { saved.remove() }
                try Data("ls".utf8).write(to: saved.folder.appendingPathComponent("history.json.backup-2"))
                try Data("ls".utf8).write(to: saved.folder.appendingPathComponent("hosts.json.backup"))
                let store = HistoryStore(url: saved.url)
                store.record("pwd", host: "h")
                #expect(saved.names.contains { $0 == "history.json.backup" || $0 == "history.json.corrupt" })
                store.clear(host: host)
                #expect(saved.names == ["history.json", "hosts.json.backup"])
                #expect(saved.text("history.json")?.contains("ls") == false)
            }
        }
    }

    @Test func clearingBeforeAnythingElseIsSavedLeavesNoCopy() throws {
        let saved = try Saved(#"{"h":[{"command":"ls"},{"count":1}]}"#, name: "history.json")
        defer { saved.remove() }
        HistoryStore(url: saved.url).clear()
        #expect(saved.names == ["history.json"])
    }

    @Test func aRejectedOrUnsavedPasswordIsAskedFor() {
        var memory = PasswordMemory()
        #expect(memory.needsPrompt(hasSaved: false, savedWasRejected: false))
        #expect(!memory.needsPrompt(hasSaved: true, savedWasRejected: false))
        #expect(memory.needsPrompt(hasSaved: true, savedWasRejected: true))
        memory.entered("typed", save: true)
        #expect(!memory.needsPrompt(hasSaved: false, savedWasRejected: true))
        memory.rejected()
        #expect(memory.signedIn() == nil, "a refused password is never stored")
        #expect(memory.needsPrompt(hasSaved: false, savedWasRejected: false))
        memory.entered("typed", save: true)
        #expect(memory.signedIn() == "typed")
        #expect(memory.signedIn() == nil)
        memory.entered("typed", save: false)
        #expect(memory.signedIn() == nil)
    }

    @Test func onlyHostsWithNothingToAskReconnect() {
        var host = HostProfile(name: "h", hostname: "h", username: "u", auth: .password)
        #expect(!host.canSignInWithoutAsking(hasSavedPassword: false) { _ in true })
        #expect(host.canSignInWithoutAsking(hasSavedPassword: true) { _ in false })
        host.auth = .key(UUID())
        #expect(!host.canSignInWithoutAsking(hasSavedPassword: true) { _ in false })
        #expect(host.canSignInWithoutAsking(hasSavedPassword: false) { _ in true })
        host.auth = .none
        #expect(host.canSignInWithoutAsking(hasSavedPassword: false) { _ in false })
    }
}
