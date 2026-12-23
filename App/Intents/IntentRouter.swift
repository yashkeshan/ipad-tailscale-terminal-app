import TotominalKit
import Foundation
import Observation

/// What Siri, Spotlight or Shortcuts asked for.
enum IntentRequest: Equatable {
    case connect(UUID)
    case practice
    case suggest(String)
    case typePinned(command: UUID, host: UUID)
}

/// Carries an intent to the front window. A request made before there is a window, as on a
/// cold launch, waits here for one.
@MainActor
@Observable
final class IntentRouter {
    private let _$observationRegistrar = LateNotice()
    static let shared = IntentRouter()

    @ObservationIgnored weak var model: AppModel?
    private(set) var pending: IntentRequest?
    private(set) var frontWindow: UUID?

    func submit(_ request: IntentRequest) {
        pending = request
    }

    func becameFront(_ window: UUID) {
        frontWindow = window
    }

    func closed(_ window: UUID) {
        if frontWindow == window { frontWindow = nil }
    }

    /// The waiting request, if it is this window's to handle.
    func take(for window: UUID) -> IntentRequest? {
        guard let request = pending, frontWindow == nil || frontWindow == window else { return nil }
        pending = nil
        return request
    }
}
