import TotominalKit
import TotominalSSH
import Foundation
import Observation
import SwiftUI
import UIKit

/// Everything the windows share: saved data and the live sessions.
@MainActor
@Observable
final class AppModel {
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            try? settingsFile.save(settings)
            for session in sessions.values {
                session.apply(settings)
            }
        }
    }

    private(set) var hosts: [HostProfile]
    let keys: KeyStore
    @ObservationIgnored let history: HistoryStore
    @ObservationIgnored let knownHosts: KnownHosts
    @ObservationIgnored private let settingsFile: JSONFile<AppSettings>
    @ObservationIgnored private let hostsFile: JSONFile<[HostProfile]>
    @ObservationIgnored private let workspaceFile: JSONFile<Workspace>
    @ObservationIgnored private let keychain: Keychain
    @ObservationIgnored private(set) var sessions: [UUID: PaneSession] = [:]
    /// Only the first window of a launch brings back the last tabs.
    @ObservationIgnored private var lastWorkspaceTaken = false
    @ObservationIgnored private var backgroundTask = UIBackgroundTaskIdentifier.invalid

    init() {
        let folder = Self.storageFolder()
        var service = AppInfo.identifier
        #if DEBUG
        if UITestSupport.isActive { service += ".uitest.\(folder.lastPathComponent)" }
        #endif
        keychain = Keychain(service: service)
        settingsFile = JSONFile(url: folder.appendingPathComponent("settings.json"))
        hostsFile = JSONFile(url: folder.appendingPathComponent("hosts.json"))
        workspaceFile = JSONFile(url: folder.appendingPathComponent("workspace.json"))
        settings = settingsFile.load() ?? AppSettings()
        hosts = hostsFile.load() ?? []
        history = HistoryStore(url: folder.appendingPathComponent("history.json"))
        knownHosts = KnownHosts(url: folder.appendingPathComponent("known_hosts.json"))
        keys = KeyStore(folder: folder, keychain: keychain)
        #if DEBUG
        if UITestSupport.isActive { UITestSupport.configure(self) }
        #endif
    }

    private static func storageFolder() -> URL {
        #if DEBUG
        if UITestSupport.isActive { return UITestSupport.storageFolder() }
        #endif
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("State", isDirectory: true)
    }

    // MARK: Hosts

    func host(_ id: UUID) -> HostProfile? {
        hosts.first { $0.id == id }
    }

    /// - Parameter password: a new password to remember, when the profile asks to save one.
    func save(_ host: HostProfile, password: String) {
        if let index = hosts.firstIndex(where: { $0.id == host.id }) {
            hosts[index] = host
        } else {
            hosts.append(host)
        }
        hosts.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        try? hostsFile.save(hosts)
        if host.auth != .password || !host.savePassword {
            keychain.remove(account: passwordAccount(host.id))
        } else if !password.isEmpty {
            keychain.set(Data(password.utf8), account: passwordAccount(host.id))
        }
    }

    func delete(_ host: HostProfile) {
        keychain.remove(account: passwordAccount(host.id))
        history.clear(host: host.id.uuidString)
        hosts.removeAll { $0.id == host.id }
        try? hostsFile.save(hosts)
    }

    func savedPassword(_ host: UUID) -> String? {
        keychain.data(account: passwordAccount(host)).map { String(decoding: $0, as: UTF8.self) }
    }

    private func passwordAccount(_ id: UUID) -> String { "password.\(id.uuidString)" }

    // MARK: Sessions

    func title(of target: PaneTarget) -> String {
        switch target {
        case .practice: "Practice shell"
        case .host(let id): host(id)?.displayName ?? "Removed host"
        }
    }

    func session(for pane: Pane) -> PaneSession {
        if let existing = sessions[pane.id] { return existing }
        let session = PaneSession(pane: pane, model: self)
        session.apply(settings)
        sessions[pane.id] = session
        return session
    }

    func end(_ paneID: UUID) {
        sessions[paneID]?.controller.disconnect()
        sessions[paneID] = nil
    }

    /// The connection a pane would use now, or nil if it first needs a password.
    func transportFactory(for target: PaneTarget, password: @escaping @MainActor () -> String?)
        -> SessionController.TransportFactory
    {
        { [unowned self] decide in
            switch target {
            case .practice:
                return PracticeTransport()
            case .host(let id):
                guard let host = host(id) else { throw DisconnectReason.failed("This host was removed.") }
                let credential: SSHCredential
                switch host.auth {
                case .none:
                    credential = .none
                case .password:
                    guard let secret = password() ?? savedPassword(id) else {
                        throw DisconnectReason.failed("No password was entered.")
                    }
                    credential = .password(secret)
                case .key(let keyID):
                    guard let material = keys.material(id: keyID) else { throw DisconnectReason.keyUnavailable }
                    credential = .key(material)
                }
                let request = SSHConnectionRequest(
                    host: host.hostname, port: host.port, username: host.username, credential: credential,
                    tmuxSession: host.tmuxSession)
                return SSHTransport(request: request, knownHosts: knownHosts, decideHostKey: decide)
            }
        }
    }

    // MARK: Appearance

    func theme(systemScheme: ColorScheme, override: String? = nil) -> AppTheme {
        Themes.theme(id: override ?? settings.activeThemeID(systemIsDark: systemScheme == .dark))
    }

    func theme(for target: PaneTarget?, systemScheme: ColorScheme) -> AppTheme {
        var override: String?
        if case .host(let id) = target { override = host(id)?.themeID }
        return theme(systemScheme: systemScheme, override: override)
    }

    func adjustFontSize(_ step: Double) {
        let range = AppSettings.fontSizeRange
        settings.fontSize = min(range.upperBound, max(range.lowerBound, settings.fontSize + step))
    }

    // MARK: Restoring and suspension

    func restoredWorkspace(from data: Data) -> Workspace {
        var workspace = (try? JSONDecoder().decode(Workspace.self, from: data)) ?? Workspace()
        if workspace.tabs.isEmpty, !lastWorkspaceTaken {
            workspace = workspaceFile.load() ?? Workspace()
        }
        lastWorkspaceTaken = true
        workspace.removeHosts(notIn: Set(hosts.map(\.id)))
        return workspace
    }

    func remember(_ workspace: Workspace) {
        try? workspaceFile.save(workspace)
    }

    /// Asks for the short grace period iPadOS offers, so brief app switches don't drop sessions.
    func enteredBackground() {
        guard backgroundTask == .invalid, sessions.values.contains(where: { $0.controller.state.isActive }) else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask { [weak self] in
            MainActor.assumeIsolated { self?.enteredForeground() }
        }
    }

    func enteredForeground() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }
}
