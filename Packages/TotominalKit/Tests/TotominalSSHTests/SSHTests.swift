#if os(Linux)
import TotominalKit
import TotominalSSH
import Foundation
import Glibc
import Testing

/// The only commands sent to the shell are echo, printf, pwd, cd, cat, seq, stty, exit,
/// uname and sleep, plus the read-only probes.
@Suite(.enabled(if: Servers.sshdPort != nil || Servers.required), .timeLimit(.minutes(2)))
struct OpenSSHTests {
    @Test(arguments: ["client_ed25519", "client_ecdsa"])
    func signsInWithAKeyAndRunsACommand(name: String) async throws {
        let client = Client(try Servers.request(credential: .key(Servers.key(name))))
        try await client.start()
        client.run("echo sum-$((40+2))")
        await client.waitFor("sum-42")
        #expect(client.states.contains(.connected))
        await client.transport.close()
        await until("close") { client.endReason == .closedByUser }
    }

    @Test func asksAboutANewServerAndRemembersIt() async throws {
        let known = KnownHosts()
        let asked = Counter()
        let request = try Servers.request()
        for _ in 0..<2 {
            let transport = SSHTransport(request: request, knownHosts: known) { prompt in
                asked.increment()
                return prompt.fingerprint.hasPrefix("SHA256:") && prompt.keyType == "ssh-ed25519"
            }
            try await transport.start(size: .standard)
            await transport.close()
        }
        #expect(asked.value == 1)
        let line = try String(contentsOfFile: "\(Servers.directory)/host_key.pub", encoding: .utf8)
        #expect(known.verdict(host: "127.0.0.1", port: request.port, publicKey: line.trimmingCharacters(in: .whitespacesAndNewlines)) == .trusted)
    }

    @Test func sendsNothingWhenTheUserDeclinesTheKey() async throws {
        let known = KnownHosts()
        let client = Client(try Servers.request(), knownHosts: known, trust: false)
        await #expect(throws: DisconnectReason.hostKeyRejected) { try await client.start() }
        await until("end") { client.endReason == .hostKeyRejected }
        #expect(known.all.isEmpty)
        #expect(client.output.isEmpty)
    }

    @Test func blocksAChangedHostKey() async throws {
        let known = KnownHosts()
        let other = try SSHKeyMaterial.generateEd25519().publicKeyLine()
        let request = try Servers.request()
        known.trust(host: "127.0.0.1", port: request.port, publicKey: other)
        let asked = Counter()
        let transport = SSHTransport(request: request, knownHosts: known) { _ in
            asked.increment()
            return true
        }
        do {
            try await transport.start(size: .standard)
            Issue.record("a changed key must block the connection")
        } catch let reason as DisconnectReason {
            guard case .hostKeyChanged(let old, let new) = reason else {
                Issue.record("unexpected reason \(reason)")
                return
            }
            #expect(old == sshFingerprint(ofPublicKeyLine: other))
            #expect(new != old)
        }
        #expect(asked.value == 0, "a changed key is never offered for a quick yes")
    }

    @Test func rejectsAnUnknownKeyWithTheAcceptedMethods() async throws {
        let client = Client(try Servers.request(credential: .key(.generateEd25519())))
        await #expect(throws: DisconnectReason.authRejected(methods: ["public key"])) { try await client.start() }
    }

    @Test func rejectsAPasswordOnAKeyOnlyServer() async throws {
        let client = Client(try Servers.request(credential: .password("not-the-password")))
        await #expect(throws: DisconnectReason.authRejected(methods: ["public key"])) { try await client.start() }
    }

    @Test func reportsARefusedPortAndAnUnknownName() async throws {
        let refused = Client(try Servers.request(port: 1))
        await #expect(throws: DisconnectReason.refused(host: "127.0.0.1", port: 1)) { try await refused.start() }
        var request = try Servers.request()
        request.host = "no-such-host.invalid"
        let unknown = Client(request)
        await #expect(throws: DisconnectReason.nameNotFound(host: "no-such-host.invalid")) { try await unknown.start() }
    }

    @Test func resizeReachesTheTerminal() async throws {
        let client = Client(try Servers.request())
        try await client.start(TerminalSize(cols: 91, rows: 27))
        client.run("stty size")
        await client.waitFor("27 91")
        client.transport.resize(TerminalSize(cols: 132, rows: 43))
        client.run("stty size")
        await client.waitFor("43 132")
        await client.transport.close()
    }

    @Test func utf8SurvivesTheRoundTrip() async throws {
        let client = Client(try Servers.request())
        try await client.start()
        client.run("printf '%s|%s\\n' 'glow 蛍 ✨' 'é ñ ∑'")
        await client.waitFor("glow 蛍 ✨|é ñ ∑\r\n")
        await client.transport.close()
    }

    @Test func aMegabyteOfOutputArrivesIntact() async throws {
        let client = Client(try Servers.request())
        try await client.start()
        client.run("echo seq-$((0+0))-begin; seq 1 200000; echo seq-$((1+1))-done")
        await client.waitFor("seq-2-done", timeout: .seconds(60))
        // Byte for byte: every line, in order, with nothing lost or repeated.
        let expected = (1...200_000).map { "\($0)\r\n" }.joined()
        let text = client.text
        let begin = try #require(text.range(of: "seq-0-begin\r\n"))
        let end = try #require(text.range(of: "seq-2-done", range: begin.upperBound..<text.endIndex))
        let received = text[begin.upperBound..<end.lowerBound]
        if received != expected[...] {
            var next = 1
            for line in received.split(whereSeparator: \.isNewline) where Int(line) == next { next += 1 }
            Issue.record("output altered: first missing number \(next), \(received.utf8.count) of \(expected.utf8.count) bytes")
        }
        #expect(client.output.count > 1_000_000)
        await client.transport.close()
    }

    @Test func probesListFilesCommandsAndBranches() async throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub dir"), withIntermediateDirectories: false)
        try Data().write(to: folder.appendingPathComponent("it's $(here).txt"))
        try Data().write(to: folder.appendingPathComponent(".hidden"))
        let git = ["-C", folder.path, "-c", "user.name=t", "-c", "user.email=t@example.invalid"]
        try await tool("/usr/bin/git", git + ["init", "-q", "-b", "trunk"])
        try await tool("/usr/bin/git", git + ["commit", "-q", "--allow-empty", "-m", "one"])
        try await tool("/usr/bin/git", git + ["branch", "feature/probe"])

        let client = Client(try Servers.request())
        try await client.start()
        let listing = try await client.transport.probe(.listDirectory(folder.path))
        #expect(Set(listing.lines).isSuperset(of: ["sub dir/", "it's $(here).txt", ".hidden", ".git/"]))
        let names = try await client.transport.probe(.commandNames)
        #expect(names.lines.contains("ls") && names.lines.contains("cat"))
        let branches = try await client.transport.probe(.gitBranches(directory: folder.path))
        #expect(Set(branches.lines) == ["trunk", "feature/probe"])
        let missing = try await client.transport.probe(.listDirectory("/no/such/place"))
        #expect(missing.lines.isEmpty)
        await client.transport.close()
        await #expect(throws: ProbeError.self) { try await client.transport.probe(.commandNames) }
    }

    @Test func eightSessionsDoNotCross() async throws {
        let request = try Servers.request()
        let clients = (0..<8).map { _ in Client(request) }
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, client) in clients.enumerated() {
                group.addTask {
                    try await client.start()
                    client.run("echo mark-$((\(index)*1000+7))x; sleep 1; echo done-$((\(index)*1000+8))")
                    await client.waitFor("done-\(index * 1000 + 8)", timeout: .seconds(30))
                }
            }
            try await group.waitForAll()
        }
        for (index, client) in clients.enumerated() {
            #expect(client.text.contains("mark-\(index * 1000 + 7)x"))
            for other in 0..<8 where other != index {
                #expect(!client.text.contains("mark-\(other * 1000 + 7)x"))
            }
            await client.transport.close()
        }
    }

    @Test func exitReportsTheStatus() async throws {
        let client = Client(try Servers.request())
        try await client.start()
        client.run("exit 3")
        await until("end") { client.endReason == .exited(status: 3) }
        #expect(client.exitStatus == .some(3))
    }

    @Test func noticesAKilledServer() async throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        let port = Int.random(in: 30000..<50000)
        let config = """
        Port \(port)
        ListenAddress 127.0.0.1
        HostKey \(Servers.directory)/host_key
        AuthorizedKeysFile \(Servers.directory)/authorized_keys
        PasswordAuthentication no
        UsePAM no
        StrictModes no
        PidFile \(folder.path)/sshd.pid
        SetEnv HISTFILE=/dev/null
        """
        let configURL = folder.appendingPathComponent("sshd_config")
        try Data((config + "\n").utf8).write(to: configURL)
        let server = try spawn(Servers.sshdBinary, ["-D", "-e", "-f", configURL.path])
        defer {
            kill(server, SIGKILL)
            waitpid(server, nil, 0)
        }

        var client = Client(try Servers.request(port: port))
        var connected = false
        for _ in 0..<50 where !connected {
            do {
                try await client.start()
                connected = true
            } catch {
                // The server may not be listening yet.
                try await Task.sleep(for: .milliseconds(100))
                client = Client(try Servers.request(port: port))
            }
        }
        try #require(connected)
        client.run("echo up-$((2+3))")
        await client.waitFor("up-5")

        // Kill this server and everything it started, and nothing else.
        // The server goes first: if the shell dies first, sshd can still report a normal end.
        for pid in [server] + (try await descendants(of: server)) {
            kill(pid, SIGKILL)
        }
        await until("loss noticed") { client.endReason != nil }
        #expect(client.endReason == .connectionLost)
    }

    private func descendants(of root: Int32) async throws -> [Int32] {
        let table = try await tool("/bin/ps", ["-A", "-o", "pid=", "-o", "ppid="])
        var children: [Int32: [Int32]] = [:]
        for row in table.split(separator: "\n") {
            let fields = row.split(separator: " ").compactMap { Int32($0) }
            if fields.count == 2 { children[fields[1], default: []].append(fields[0]) }
        }
        var result: [Int32] = []
        var queue = [root]
        while let next = queue.popLast() {
            for child in children[next] ?? [] {
                result.append(child)
                queue.append(child)
            }
        }
        return result
    }

    @Test @MainActor func completesAgainstARealShell() async throws {
        let folder = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data("glow\n".utf8).write(to: folder.appendingPathComponent("spinner notes.txt"))
        let request = try Servers.request()
        let history = HistoryStore()
        let surface = HeadlessSurface()
        let session = SessionController(historyKey: "ssh", history: history) { decide in
            SSHTransport(request: request, knownHosts: KnownHosts(), decideHostKey: decide)
        }
        session.surface = surface
        surface.controller = session
        session.connect()
        await until("host key question") { session.hostKeyPrompt != nil }
        try #require(session.hostKeyPrompt != nil, "state: \(session.state)")
        #expect(session.state == .verifyingHost)
        session.answerHostKey(true)
        await until("connected") { session.state == .connected }
        try #require(session.state == .connected, "state: \(session.state)")
        await until("prompt") { surface.text.contains("$") || surface.text.contains("#") }
        // Wait for the prompt to settle before typing.
        try await Task.sleep(for: .milliseconds(700))

        func type(_ text: String) async throws {
            for character in text {
                let revision = session.outputRevision
                session.send(Array(String(character).utf8))
                await until("echo of \(character)") { session.outputRevision != revision }
            }
        }
        func run() async throws {
            session.send([0x0D])
            try await Task.sleep(for: .milliseconds(700))
        }

        try await type("cd \(folder.path)")
        try await run()
        try await type("cat spin")
        await until("path suggestion") { session.ghost == "ner\\ notes.txt" }
        #expect(session.acceptGhost())
        await until("accepted") { surface.text.contains("cat firener\\ notes.txt") }
        try await run()
        await until("file contents") { surface.text.contains("\nglow") }
        await until("history") { history.entries(host: "ssh").contains { $0.command == "cat firener\\ notes.txt" } }

        try await type("cat fi")
        #expect(session.completions.suggestions.first?.kind == .history)
        session.send([0x03])
        session.disconnect()
        #expect(session.state == .disconnected(.closedByUser))
    }
}

/// Password sign-in against the small server in scripts/password-server.
@Suite(.enabled(if: Servers.passwordPort != nil), .timeLimit(.minutes(2)))
struct PasswordTests {
    @Test func signsInWithAPassword() async throws {
        let client = Client(try Servers.request(
            credential: .password(Servers.password), port: Servers.passwordPort, username: "tester"))
        try await client.start()
        await client.waitFor("password sign-in ok")
        client.run("echo typed")
        await client.waitFor("you said: echo typed")
        await client.transport.close()
    }

    @Test func explainsAWrongPassword() async throws {
        let client = Client(try Servers.request(
            credential: .password(Servers.password + "x"), port: Servers.passwordPort, username: "tester"))
        await #expect(throws: DisconnectReason.authRejected(methods: ["password"])) { try await client.start() }
    }
}

/// Tailscale's own demo of its SSH server behaviour: `none` sign-in preceded by banners.
@Suite(.enabled(if: Servers.nonePort != nil), .timeLimit(.minutes(2)))
struct NoneAuthTests {
    @Test func signsInWithoutACredentialAndShowsBanners() async throws {
        let client = Client(try Servers.request(credential: SSHCredential.none, port: Servers.nonePort, username: "guest"))
        try await client.start()
        await client.waitFor("Hello user \"guest\", it worked.")
        #expect(client.banners.contains { $0.contains("doing none auth") })
        #expect(client.banners.contains { $0.contains("access granted") })
        let links = client.banners.flatMap { BannerLinks.find(in: $0) }
        #expect(links.map(\.absoluteString).contains("https://github.com/tailscale/tailscale"))
        client.transport.write([0x03])
        await until("end") { client.endReason == .exited(status: 1) }
    }

    @Test func explainsADeniedUser() async throws {
        let client = Client(try Servers.request(credential: SSHCredential.none, port: Servers.nonePort, username: "denyme"))
        await #expect(throws: DisconnectReason.self) { try await client.start() }
        await until("banner") { client.banners.contains { $0.contains("denyme is not allowed") } }
        #expect(client.banners.contains { $0.contains("denyme is not allowed") })
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.withLock { count += 1 } }
    var value: Int { lock.withLock { count } }
}
#endif
