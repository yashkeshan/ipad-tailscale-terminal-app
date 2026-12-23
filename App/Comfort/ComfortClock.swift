import TotominalKit
import Foundation
import Observation
import UIKit

/// Keeps track of how far the evening has come. It lives as long as the app does.
@MainActor
@Observable
final class ComfortClock {
    private let _$observationRegistrar = LateNotice()
    /// From 0 by day to 1 late at night, in steps too small to see.
    private(set) var evening: Double = 0
    /// Increase Contrast keeps every theme as designed.
    private(set) var increaseContrast = false
    @ObservationIgnored private var timer: Timer?

    /// Slow enough to cost nothing. The colours move over more than an hour.
    private static let interval: TimeInterval = 3 * 60

    init() {
        observe(UIApplication.didBecomeActiveNotification) { clock in
            clock.refresh()
            clock.startTimer()
        }
        observe(UIApplication.willResignActiveNotification) { $0.stopTimer() }
        observe(UIApplication.significantTimeChangeNotification) { $0.refresh() }
        observe(.NSSystemTimeZoneDidChange) { $0.refresh() }
        observe(UIAccessibility.darkerSystemColorsStatusDidChangeNotification) { $0.refresh() }
        // The clock is made before the application is, so the timer waits for it to be active.
        refresh()
    }

    /// What to pass to `AppTheme.warmed(by:)`.
    func amount(for settings: AppSettings) -> Double {
        // Read the time only when it matters, so other modes never redraw as it passes.
        ComfortSchedule.quantised(ComfortSchedule.amount(
            settings: settings, evening: settings.comfort == .evening ? evening : 0,
            increaseContrast: increaseContrast))
    }

    /// Writes only real changes, because every write redraws the views that read it.
    private func refresh() {
        let now = ComfortSchedule.quantised(ComfortSchedule.amount(at: Date(), timeZone: .current))
        if now != evening { evening = now }
        let contrast = UIAccessibility.isDarkerSystemColorsEnabled
        if contrast != increaseContrast { increaseContrast = contrast }
    }

    private func startTimer() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        timer.tolerance = 30
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func observe(_ name: Notification.Name, _ action: @escaping @MainActor @Sendable (ComfortClock) -> Void) {
        // Delivered on the main queue, whichever thread posted it.
        _ = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                if let self { action(self) }
            }
        }
    }
}
