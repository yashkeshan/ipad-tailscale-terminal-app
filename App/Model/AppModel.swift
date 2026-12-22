import TotominalKit
import Foundation
import Observation
import SwiftUI

/// Everything the windows share.
@MainActor
@Observable
final class AppModel {
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            try? settingsFile.save(settings)
        }
    }

    @ObservationIgnored let history: HistoryStore
    @ObservationIgnored private let settingsFile: JSONFile<AppSettings>

    init() {
        let folder = Self.storageFolder()
        settingsFile = JSONFile(url: folder.appendingPathComponent("settings.json"))
        settings = settingsFile.load() ?? AppSettings()
        history = HistoryStore(url: folder.appendingPathComponent("history.json"))
    }

    private static func storageFolder() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        #if DEBUG
        if UITestSupport.isActive { return UITestSupport.freshStorage() }
        #endif
        return base.appendingPathComponent("State", isDirectory: true)
    }

    func theme(systemScheme: ColorScheme) -> AppTheme {
        Themes.theme(id: settings.activeThemeID(systemIsDark: systemScheme == .dark))
    }

    func makePracticeSession(id: UUID = UUID()) -> PaneSession {
        let controller = SessionController(id: id, historyKey: "practice", history: history) { _ in
            PracticeTransport()
        }
        return PaneSession(controller: controller, title: "Practice shell")
    }
}
