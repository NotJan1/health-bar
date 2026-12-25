import AppKit
import Combine
import Foundation
import HealthBarCore

/// Shared owner of the engine, settings, and stat layout.
///
/// Both the SwiftUI scene and the `NSApplicationDelegate` need these, and the
/// delegate has no way to reach values held in the `App` struct, so they live
/// here.
@MainActor
final class AppState {
    static let shared = AppState()

    let engine: StatsEngine
    let preferences: Preferences
    let settings: AppSettings
    let power: PowerStateMonitor

    private var cancellables: Set<AnyCancellable> = []
    private var appliedRefreshRate: RefreshRate?

    private init() {
        // Settings first: providers read the unit settings as they take their
        // first sample.
        settings = AppSettings()
        power = PowerStateMonitor()
        engine = StatsEngine(providers: ProviderRegistry.makeAll())
        preferences = Preferences(availableStats: engine.availableStats)

        // dropFirst: a @Published publisher emits its current value on
        // subscription, which would reach NSApp before it exists. The initial
        // appearance is applied in start() instead.
        settings.$appearance
            .dropFirst()
            .sink { [weak self] mode in self?.applyAppearance(mode) }
            .store(in: &cancellables)

        // Anything that can change the effective refresh rate: the user's
        // choice, either automatic rule, or the power state itself.
        Publishers.MergeMany(
            settings.$refreshRate.map { _ in () }.eraseToAnyPublisher(),
            settings.$autoFastOnPower.map { _ in () }.eraseToAnyPublisher(),
            settings.$autoSaverInLowPower.map { _ in () }.eraseToAnyPublisher(),
            power.$isOnACPower.map { _ in () }.eraseToAnyPublisher(),
            power.$isLowPowerMode.map { _ in () }.eraseToAnyPublisher()
        )
        .dropFirst()
        .sink { [weak self] in
            // Let the publisher finish before reading the new value.
            DispatchQueue.main.async { self?.applyRefreshRate() }
        }
        .store(in: &cancellables)

        Publishers.MergeMany(
            preferences.$order.map { _ in () }.eraseToAnyPublisher(),
            preferences.$visible.map { _ in () }.eraseToAnyPublisher(),
            settings.$maxMenuBarStats.map { _ in () }.eraseToAnyPublisher()
        )
        .sink { [weak self] in
            // Let the publisher finish before reading the new value.
            DispatchQueue.main.async { self?.applyMenuBarStats() }
        }
        .store(in: &cancellables)
        applyMenuBarStats()
    }

    /// Tells the engine what the row draws. Stats folded into "+N" are not
    /// drawn, so they needn't be polled.
    private func applyMenuBarStats() {
        engine.menuBarStats = Array(preferences.menuBarStats.prefix(settings.maxMenuBarStats))
    }

    /// Called from `applicationDidFinishLaunching`.
    ///
    /// `AppState` is built while the `App` struct initialises, which happens
    /// before `NSApplication` exists — so anything touching `NSApp` has to wait
    /// until launch rather than run in `init`.
    func start() {
        applyAppearance(settings.appearance)
        applyRefreshRate()
        SystemInfo.warmModelName()
        engine.start()
    }

    /// The rate currently in force, after the automatic rules.
    var effectiveRefreshRate: RefreshRate {
        settings.effectiveRefreshRate(
            isOnAC: power.isOnACPower,
            isLowPowerMode: power.isLowPowerMode
        )
    }

    var refreshOverrideReason: String? {
        settings.refreshOverrideReason(
            isOnAC: power.isOnACPower,
            isLowPowerMode: power.isLowPowerMode
        )
    }

    private func applyRefreshRate() {
        let rate = effectiveRefreshRate
        // The cadence is baked into the polling timer, so only rebuild it when
        // the rate actually changed.
        guard rate != appliedRefreshRate else { return }
        appliedRefreshRate = rate

        RuntimeSettings.refreshMultiplier = rate.multiplier
        if engine.isRunning { engine.restart() }
    }

    private func applyAppearance(_ mode: AppearanceMode) {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
