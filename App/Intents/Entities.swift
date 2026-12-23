import TotominalKit
import AppIntents
import CoreSpotlight
import Foundation

/// A saved computer as the system knows it: its id and its name, never its address or user.
struct HostEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Computer"
    static let defaultQuery = HostQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)")
    }

    /// Nil for a computer without a name, since it is shown by its address.
    init?(_ host: HostProfile) {
        let name = AssistantFilter.plainText(host.name, limit: 60)
        guard !name.isEmpty, host.name != host.hostname else { return nil }
        id = host.id
        self.name = name
    }
}

struct HostQuery: EntityStringQuery {
    @MainActor private var shared: [HostEntity] {
        guard let model = IntentRouter.shared.model, model.settings.sharesWithSiri else { return [] }
        return model.hosts.compactMap { HostEntity($0) }
    }

    @MainActor func entities(for identifiers: [UUID]) async throws -> [HostEntity] {
        shared.filter { identifiers.contains($0.id) }
    }

    @MainActor func entities(matching string: String) async throws -> [HostEntity] {
        shared.filter { $0.name.localizedStandardContains(string) }
    }

    @MainActor func suggestedEntities() async throws -> [HostEntity] {
        shared
    }
}

struct PinnedCommandEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Pinned command"
    static let defaultQuery = PinnedCommandQuery()

    let id: UUID
    let command: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(command)")
    }
}

struct PinnedCommandQuery: EntityStringQuery {
    @MainActor private var shared: [PinnedCommandEntity] {
        guard let model = IntentRouter.shared.model, model.settings.sharesWithSiri else { return [] }
        return model.pinned.map { PinnedCommandEntity(id: $0.id, command: $0.command) }
    }

    @MainActor func entities(for identifiers: [UUID]) async throws -> [PinnedCommandEntity] {
        shared.filter { identifiers.contains($0.id) }
    }

    @MainActor func entities(matching string: String) async throws -> [PinnedCommandEntity] {
        shared.filter { $0.command.localizedStandardContains(string) }
    }

    @MainActor func suggestedEntities() async throws -> [PinnedCommandEntity] {
        shared
    }
}
