import TotominalKit
import AppIntents
import CoreSpotlight
import Foundation

/// Keeps what Spotlight and Siri hold in step with the saved computers.
@MainActor
enum SiriSharing {
    /// Updates run one after another, so that an older list can't overwrite a newer one.
    private static var last: Task<Void, Never>?

    private static var isOff: Bool {
        #if DEBUG
        // Tests leave nothing in the simulator's index.
        return UITestSupport.isActive
        #else
        return false
        #endif
    }

    /// Call at launch and whenever the computers or the setting change.
    static func refresh(_ model: AppModel) {
        // Unreadable data would look like no computers at all.
        guard !isOff, model.storageReady else { return }
        let shares = model.settings.sharesWithSiri
        let hosts = shares ? model.hosts.compactMap { HostEntity($0) } : []
        enqueue {
            await index(hosts)
            if !shares { await deleteAllDonations() }
        }
    }

    /// Removes what was donated about a computer that has been deleted.
    static func forget(_ host: HostProfile) {
        guard !isOff, let entity = HostEntity(host) else { return }
        enqueue { await deleteDonations(about: entity) }
    }

    /// Lets the system suggest connecting to a computer the user often connects to.
    static func connected(_ host: HostProfile, model: AppModel) {
        guard !isOff, model.settings.sharesWithSiri, let entity = HostEntity(host) else { return }
        enqueue { await donate(entity) }
    }

    private static func enqueue(_ work: @escaping @Sendable () async -> Void) {
        let earlier = last
        last = Task {
            await earlier?.value
            await work()
        }
    }

    private nonisolated static func index(_ hosts: [HostEntity]) async {
        let index = CSSearchableIndex.default()
        try? await index.deleteAppEntities(ofType: HostEntity.self)
        if !hosts.isEmpty { try? await index.indexAppEntities(hosts) }
        TotominalShortcuts.updateAppShortcutParameters()
    }

    private nonisolated static func donate(_ entity: HostEntity) async {
        let intent = ConnectIntent()
        intent.target = entity
        _ = try? await IntentDonationManager.shared.donate(intent: intent)
    }

    private nonisolated static func deleteDonations(about entity: HostEntity) async {
        _ = try? await IntentDonationManager.shared.deleteDonations(
            matching: .entityIdentifier(EntityIdentifier(for: entity)))
    }

    private nonisolated static func deleteAllDonations() async {
        _ = try? await IntentDonationManager.shared.deleteDonations(matching: .intentType(ConnectIntent.self))
        _ = try? await IntentDonationManager.shared.deleteDonations(matching: .intentType(TypePinnedCommandIntent.self))
    }
}
