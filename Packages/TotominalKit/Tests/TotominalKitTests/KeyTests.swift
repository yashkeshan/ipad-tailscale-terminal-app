import Crypto
import Foundation
import Testing
@testable import TotominalKit

/// Keys are generated at run time; none are committed.
@Suite struct KeyTests {
    #if os(Linux) || os(macOS)
    static func keygen(_ arguments: [String]) throws -> (private: String, public: String, fingerprint: String) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("totominal-keys-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("key").path
        var args = arguments + ["-f", path, "-q", "-C", "test@totominal"]
        if !args.contains("-N") { args += ["-N", ""] }
        _ = try tool("/usr/bin/ssh-keygen", args)
        let publicLine = try String(contentsOfFile: path + ".pub", encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
        let listing = try tool("/usr/bin/ssh-keygen", ["-l", "-f", path + ".pub"])
        let fingerprint = listing.split(separator: " ")[1]
        return (try String(contentsOfFile: path, encoding: .utf8), publicLine, String(fingerprint))
    }

    static func tool(_ path: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return String(decoding: data, as: UTF8.self)
    }

    @Test(arguments: [["-t", "ed25519"], ["-t", "ecdsa", "-b", "256"], ["-t", "ecdsa", "-b", "384"], ["-t", "ecdsa", "-b", "521"]])
    func importsOpenSSHKeys(arguments: [String]) throws {
        // Repeated so that scalars with leading zero bytes are likely to be covered.
        for _ in 0..<5 {
            let made = try Self.keygen(arguments)
            let parsed = try OpenSSHKeyParser.parse(made.private)
            #expect(try parsed.key.publicKeyLine(comment: parsed.comment) == made.public)
            #expect(sshFingerprint(ofPublicKeyLine: made.public) == made.fingerprint)
            #expect("\(parsed.key)".contains("redacted"))
        }
    }

    @Test func explainsKeysItCannotUse() throws {
        let encrypted = try Self.keygen(["-t", "ed25519", "-N", "correct horse"])
        #expect(throws: KeyImportError.passphraseProtected) { try OpenSSHKeyParser.parse(encrypted.private) }
        let rsa = try Self.keygen(["-t", "rsa", "-b", "2048"])
        #expect(throws: KeyImportError.rsaUnsupported) { try OpenSSHKeyParser.parse(rsa.private) }
        #expect(throws: KeyImportError.publicKeyGiven) { try OpenSSHKeyParser.parse(rsa.public) }
        #expect(throws: KeyImportError.notAPrivateKey) { try OpenSSHKeyParser.parse("hello") }
        #expect(throws: KeyImportError.corrupt) {
            try OpenSSHKeyParser.parse("-----BEGIN OPENSSH PRIVATE KEY-----\nAAAA\n-----END OPENSSH PRIVATE KEY-----")
        }
    }

    #endif

    /// Writes the `openssh-key-v1` layout, so the parser is also covered where
    /// `ssh-keygen` can't run.
    static func openSSHFile(seed: Data, publicKey: Data, cipher: String = "none") -> String {
        func string(_ value: Data) -> Data {
            withUnsafeBytes(of: UInt32(value.count).bigEndian) { Data($0) } + value
        }
        func text(_ value: String) -> Data { string(Data(value.utf8)) }
        let publicBlob = text("ssh-ed25519") + string(publicKey)
        var secret = Data([1, 2, 3, 4, 1, 2, 3, 4]) + text("ssh-ed25519") + string(publicKey)
        secret += string(seed + publicKey) + text("made in a test")
        var pad: UInt8 = 1
        while secret.count % 8 != 0 {
            secret.append(pad)
            pad += 1
        }
        var file = Data("openssh-key-v1\0".utf8) + text(cipher) + text(cipher == "none" ? "none" : "bcrypt")
        file += string(Data()) + Data([0, 0, 0, 1]) + string(publicBlob) + string(secret)
        return "-----BEGIN OPENSSH PRIVATE KEY-----\n\(file.base64EncodedString(options: .lineLength64Characters))\n-----END OPENSSH PRIVATE KEY-----\n"
    }

    @Test func parsesTheOpenSSHLayout() throws {
        let key = Curve25519.Signing.PrivateKey()
        let file = Self.openSSHFile(seed: key.rawRepresentation, publicKey: key.publicKey.rawRepresentation)
        let parsed = try OpenSSHKeyParser.parse(file)
        #expect(parsed.comment == "made in a test")
        #expect(try parsed.key.publicKeyLine() == SSHKeyMaterial(storage: .ed25519(key.rawRepresentation)).publicKeyLine())
        let locked = Self.openSSHFile(
            seed: key.rawRepresentation, publicKey: key.publicKey.rawRepresentation, cipher: "aes256-ctr")
        #expect(throws: KeyImportError.passphraseProtected) { try OpenSSHKeyParser.parse(locked) }
        #expect(throws: KeyImportError.rsaUnsupported) {
            try OpenSSHKeyParser.parse("-----BEGIN RSA PRIVATE KEY-----\nAAAA\n-----END RSA PRIVATE KEY-----")
        }
    }

    @Test func generatesKeysAndAnInstallCommand() throws {
        let key = SSHKeyMaterial.generateEd25519()
        let line = try key.publicKeyLine(comment: "Me's iPad; $(id)")
        #expect(line.hasPrefix("ssh-ed25519 AAAA"))
        #expect(line.hasSuffix(" Me-s-iPad----id-"))
        let command = SSHKeyMaterial.installCommand(publicKeyLine: line)
        #expect(command.contains("echo '\(line)' >> ~/.ssh/authorized_keys"))
    }

    @Test func knownHostsTrustOnFirstUseAndBlockChanges() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        let hosts = KnownHosts(url: url)
        let a = try SSHKeyMaterial.generateEd25519().publicKeyLine()
        let b = try SSHKeyMaterial.generateEd25519().publicKeyLine()
        #expect(hosts.verdict(host: "Spark", port: 22, publicKey: a) == .unknown(fingerprint: sshFingerprint(ofPublicKeyLine: a)!))
        hosts.trust(host: "Spark", port: 22, publicKey: a)
        let reloaded = KnownHosts(url: url)
        #expect(reloaded.verdict(host: "spark", port: 22, publicKey: a + " comment") == .trusted)
        #expect(reloaded.verdict(host: "spark", port: 22, publicKey: b) == .changed(
            oldFingerprint: sshFingerprint(ofPublicKeyLine: a)!, newFingerprint: sshFingerprint(ofPublicKeyLine: b)!))
        if case .unknown = reloaded.verdict(host: "spark", port: 2222, publicKey: a) {} else { Issue.record("port is part of the key") }
        reloaded.forget(host: "spark", port: 22)
        #expect(reloaded.all.isEmpty)
    }
}
