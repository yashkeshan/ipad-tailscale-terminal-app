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
    private let _$observationRegistrar = LateNotice()
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            do {
                try settingsFile.save(settings)
            } catch {
                saveFailed(error)
            }
            for session in sessions.values {
                session.apply(settings)
            }
            if settings.sharesWithSiri != oldValue.sharesWithSiri { SiriSharing.refresh(self) }
        }
    }

    private(set) var hosts: [HostProfile]
    private(set) var pinned: [PinnedCommand] = []
    /// Computers whose last try to connect failed, since the app opened.
    private(set) var failedHosts: Set<UUID> = []
    /// Panes the app connects by itself, which say nothing about what the user wants.
    @ObservationIgnored private var unprompted: Set<UUID> = []
    let comfortClock = ComfortClock()
    /// False while saved data exists but can't be read, as before the first unlock.
    private(set) var storageReady = true
    /// Things the user should be told, shown one alert at a time.
    private(set) var notices: [String] = []
    /// Hosts whose saved password the server refused.
    @ObservationIgnored private(set) var rejectedPasswords: Set<UUID> = []
    @ObservationIgnored private var reportedSaveFailure = false
    @ObservationIgnored private var reportedProblems: Set<String> = []
    let keys: KeyStore
    @ObservationIgnored let history: HistoryStore
    @ObservationIgnored private let pinnedStore: PinnedStore
    @ObservationIgnored let knownHosts: KnownHosts
    @ObservationIgnored private let settingsFile: JSONFile<AppSettings>
    @ObservationIgnored private let hostsFile: JSONFile<Entries<HostProfile>>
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
            folder: folder, dataFiles: ["settings.json", "hosts.json", "keys.json", "known_hosts.json", "pinned.json"]) {
            keychain.removeAll()
        }
        settingsFile = JSONFile(url: folder.appendingPathComponent("settings.json"))
        hostsFile = JSONFile(url: folder.appendingPathComponent("hosts.json"))
        workspaceFile = JSONFile(url: folder.appendingPathComponent("workspace.json"))
        settings = settingsFile.load() ?? AppSettings()
        hosts = HostProfile.withBadges(hostsFile.load()?.elements ?? [])
        history = HistoryStore(url: folder.appendingPathComponent("history.json"))
        knownHosts = KnownHosts(url: folder.appendingPathComponent("known_hosts.json"))
        pinnedStore = PinnedStore(url: folder.appendingPathComponent("pinned.json"))
        keys = KeyStore(folder: folder, keychain: keychain)
        pinned = pinnedStore.commands
        _ = workspaceFile.load()
        storageReady = canReadEverything
        reportLoadProblems()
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
        updated = HostProfile.withBadges(updated)
        updated.sort { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
        do {
            try hostsFile.save(Entries(updated))
        } catch {
            return error.localizedDescription
        }
        hosts = updated
        SiriSharing.refresh(self)
        if !password.isEmpty || host.auth != .password { rejectedPasswords.remove(host.id) }
        if host.auth != .password || !host.savePassword {
            keychain.remove(account: passwordAccount(host.id))
        } else if !password.isEmpty, !keychain.set(Data(password.utf8), account: passwordAccount(host.id)) {
            return "The computer was saved, but the password couldn't be stored in the Keychain. Any earlier password is unchanged."
        }
        return nil
    }

    func delete(_ host: HostProfile) {
        let remaining = hosts.filter { $0.id != host.id }
        do {
            try hostsFile.save(Entries(remaining))
        } catch {
            notices.append("The computer couldn't be deleted. \(error.localizedDescription)")
            return
        }
        hosts = remaining
        failedHosts.remove(host.id)
        keychain.remove(account: passwordAccount(host.id))
        history.clear(host: host.id.uuidString)
        SiriSharing.forget(host)
        SiriSharing.refresh(self)
    }

    // MARK: Pinned commands

    /// - Returns: why it couldn't be pinned, or nil.
    func pin(_ command: String) -> String? {
        let problem = pinnedStore.pin(command)
        pinned = pinnedStore.commands
        return problem?.message
    }

    func unpin(_ command: String) -> String? {
        let problem = pinnedStore.unpin(command)
        pinned = pinnedStore.commands
        return problem?.message
    }

    // MARK: Signing in

    /// Stores a password the server has just accepted.
    func rememberPassword(_ password: String, for id: UUID) {
        guard var host = host(id), host.auth == .password else { return }
        host.savePassword = true
        if let failure = save(host, password: password) {
            notices.append("The password wasn't saved. \(failure)")
        }
    }

    func passwordAccepted(_ id: UUID) {
        rejectedPasswords.remove(id)
    }

    func passwordRejected(_ id: UUID) {
        rejectedPasswords.insert(id)
    }

    func canSignInWithoutAsking(_ id: UUID) -> Bool {
        guard let host = host(id) else { return false }
        return host.canSignInWithoutAsking(
            hasSavedPassword: !rejectedPasswords.contains(id) && savedPassword(id) != nil,
            hasKey: { keys.material(id: $0) != nil })
    }

    // MARK: Notices

    func tell(_ notice: String) {
        notices.append(notice)
    }

    func dismissNotice() {
        if !notices.isEmpty { notices.removeFirst() }
    }

    /// Said once per launch, not on every change.
    private func saveFailed(_ error: any Error) {
        guard !reportedSaveFailure else { return }
        reportedSaveFailure = true
        notices.append("Your latest changes couldn't be saved. \(error.localizedDescription)")
    }

    private func reportLoadProblems() {
        let found: [(String, LoadProblem?, String)] = [
            ("hosts", hostsFile.problem, "saved computers"),
            ("settings", settingsFile.problem, "settings"),
            ("keys", keys.loadProblem, "list of SSH keys"),
            ("tabs", workspaceFile.problem, "open tabs"),
            ("history", history.loadProblem, "command history"),
            ("pinned", pinnedStore.loadProblem, "pinned commands"),
        ]
        for (name, problem, what) in found {
            guard let problem, reportedProblems.insert(name).inserted else { continue }
            let part = problem == .damaged ? "Your \(what) couldn't be read." : "Part of your \(what) couldn't be read."
            notices.append(part + " A copy of the original file is kept on this device.")
        }
        if knownHosts.isDamaged, reportedProblems.insert("knownHosts").inserted {
            notices.append(
                "The saved server keys are damaged, so Totominal won't connect until you choose Start Over "
                    + "in Settings, Trusted Computers.")
        }
    }

    // MARK: Storage that couldn't be read

    private var canReadEverything: Bool {
        !settingsFile.isUnreadable && !hostsFile.isUnreadable && !workspaceFile.isUnreadable && !keys.isUnreadable
            && !pinnedStore.isUnreadable
    }

    /// Called once the device is unlocked, and when the app becomes active.
    func reloadUnreadableStorage() {
        knownHosts.reloadIfUnreadable()
        history.reloadIfUnreadable()
        guard !storageReady else { return }
        if settingsFile.isUnreadable, let saved = settingsFile.load() { settings = saved }
        if hostsFile.isUnreadable, let saved = hostsFile.load() { hosts = HostProfile.withBadges(saved.elements) }
        keys.reloadIfUnreadable()
        pinnedStore.reloadIfUnreadable()
        pinned = pinnedStore.commands
        if workspaceFile.isUnreadable { _ = workspaceFile.load() }
        storageReady = canReadEverything
        reportLoadProblems()
        SiriSharing.refresh(self)
    }

    func savedPassword(_ host: UUID) -> String? {
        keychain.data(account: passwordAccount(host)).map { String(decoding: $0, as: UTF8.self) }
    }

    private func passwordAccount(_ id: UUID) -> String { "password.\(id.uuidString)" }

    // MARK: Sessions

    func title(of target: PaneTarget) -> String {
        switch target {
        case .practice: "Practice shell"
        case .host(let id): host(id)?.displayName ?? "Removed computer"
        }
    }

    func session(for pane: Pane) -> PaneSession {
        if let existing = sessions[pane.id] { return existing }
        let session = PaneSession(pane: pane, model: self)
        session.apply(settings)
        sessions[pane.id] = session
        watch(session, pane: pane)
        return session
    }

    /// Call before connecting a pane the user didn't ask to connect just now.
    func connectsByItself(_ paneID: UUID) {
        unprompted.insert(paneID)
    }

    /// Notes how each try to reach a computer went, after the pane has done its own part.
    private func watch(_ session: PaneSession, pane: Pane) {
        guard case .host(let hostID) = pane.target else { return }
        let earlier = session.controller.onStateChange
        let paneID = pane.id
        session.controller.onStateChange = { [weak self] state in
            earlier?(state)
            self?.connectionChanged(to: state, host: hostID, pane: paneID)
        }
    }

    private func connectionChanged(to state: SessionState, host id: UUID, pane: UUID) {
        switch state {
        case .connected:
            failedHosts.remove(id)
            if unprompted.remove(pane) == nil, let host = host(id) { SiriSharing.connected(host, model: self) }
        case .disconnected(let reason):
            unprompted.remove(pane)
            if reason.isFailure { failedHosts.insert(id) }
        default:
            break
        }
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
                #if DEBUG
                return PracticeTransport(replyPause: UITestSupport.replyPause)
                #else
                return PracticeTransport()
                #endif
            case .host(let id):
                guard let host = host(id) else { throw DisconnectReason.failed("This computer was removed.") }
                let credential: SSHCredential
                switch host.auth {
                case .none:
                    credential = .none
                case .password:
                    guard let secret = password() ?? (rejectedPasswords.contains(id) ? nil : savedPassword(id)) else {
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

    /// The colours to show now, warmed in the evening. Both ways of asking come through here.
    func theme(systemScheme: ColorScheme, override: String? = nil) -> AppTheme {
        Themes.theme(id: override ?? settings.activeThemeID(systemIsDark: systemScheme == .dark))
            .warmed(by: comfortClock.amount(for: settings))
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
        reportLoadProblems()
        workspace.removeHosts(notIn: Set(hosts.map(\.id)))
        return workspace
    }

    func remember(_ workspace: Workspace) {
        guard storageReady else { return }
        do {
            try workspaceFile.save(workspace)
        } catch {
            saveFailed(error)
        }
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
