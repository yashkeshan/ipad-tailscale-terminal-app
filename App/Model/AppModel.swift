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
    /// False while saved data exists but can't be read, as before the first unlock.
    private(set) var storageReady = true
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
        // iOS keeps Keychain items after an app is deleted, so clear any that are left over.
        if InstallMarker.claimFreshInstall(
            folder: folder, dataFiles: ["settings.json", "hosts.json", "keys.json", "known_hosts.json"]) {
            keychain.removeAll()
        }
        settingsFile = JSONFile(url: folder.appendingPathComponent("settings.json"))
        hostsFile = JSONFile(url: folder.appendingPathComponent("hosts.json"))
        workspaceFile = JSONFile(url: folder.appendingPathComponent("workspace.json"))
        settings = settingsFile.load() ?? AppSettings()
        hosts = hostsFile.load() ?? []
        history = HistoryStore(url: folder.appendingPathComponent("history.json"))
        knownHosts = KnownHosts(url: folder.appendingPathComponent("known_hosts.json"))
        keys = KeyStore(folder: folder, keychain: keychain)
        _ = workspaceFile.load()
        storageReady = canReadEverything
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
    /// - Returns: what went wrong, or nil.
    func save(_ host: HostProfile, password: String) -> String? {
        var updated = hosts.filter { $0.id != host.id }
        updated.append(host)
        updated.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        do {
            try hostsFile.save(updated)
        } catch {
            return error.localizedDescription
        }
        hosts = updated
        if host.auth != .password || !host.savePassword {
            keychain.remove(account: passwordAccount(host.id))
        } else if !password.isEmpty, !keychain.set(Data(password.utf8), account: passwordAccount(host.id)) {
            return "The host was saved, but the password couldn't be stored in the Keychain. Any earlier password is unchanged."
        }
        return nil
    }

    func delete(_ host: HostProfile) {
        let remaining = hosts.filter { $0.id != host.id }
        guard (try? hostsFile.save(remaining)) != nil else { return }
        hosts = remaining
        keychain.remove(account: passwordAccount(host.id))
        history.clear(host: host.id.uuidString)
    }

    // MARK: Storage that couldn't be read

    private var canReadEverything: Bool {
        !settingsFile.isUnreadable && !hostsFile.isUnreadable && !workspaceFile.isUnreadable && !keys.isUnreadable
    }

    /// Called once the device is unlocked, and when the app becomes active.
    func reloadUnreadableStorage() {
        knownHosts.reloadIfUnreadable()
        history.reloadIfUnreadable()
        guard !storageReady else { return }
        if settingsFile.isUnreadable, let saved = settingsFile.load() { settings = saved }
        if hostsFile.isUnreadable, let saved = hostsFile.load() { hosts = saved }
        keys.reloadIfUnreadable()
        if workspaceFile.isUnreadable { _ = workspaceFile.load() }
        storageReady = canReadEverything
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

    /// Nil until the hosts can be read, so tabs for them aren't thrown away.
    func restoredWorkspace(from data: Data) -> Workspace? {
        guard storageReady else { return nil }
        var workspace = (try? JSONDecoder().decode(Workspace.self, from: data)) ?? Workspace()
        if workspace.tabs.isEmpty, !lastWorkspaceTaken {
            workspace = workspaceFile.load() ?? Workspace()
        }
        lastWorkspaceTaken = true
        workspace.removeHosts(notIn: Set(hosts.map(\.id)))
        return workspace
    }

    func remember(_ workspace: Workspace) {
        guard storageReady else { return }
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
