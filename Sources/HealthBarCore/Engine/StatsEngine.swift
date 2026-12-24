import Foundation
import Combine

/// The readings one part of the UI is showing.
///
/// The menu bar row and the panel each have their own, so a change to a stat
/// only one of them shows does not redraw the other.
@MainActor
public final class ReadingFeed: ObservableObject {
    @Published public private(set) var readings: [StatID: StatReading] = [:]

    public func reading(for stat: StatID) -> StatReading {
        readings[stat] ?? .unavailable
    }

    /// Publishes only when something differs; assigning an equal value would
    /// still redraw every observer.
    fileprivate func update(_ new: [StatID: StatReading]) {
        if new != readings { readings = new }
    }
}

/// Polls the stats that are on screen on a background queue and publishes the
/// readings on the main queue.
///
/// With the panel closed that is only the menu bar row. `MenuBarExtra` keeps
/// the panel's view alive while its window is hidden, so publishing to it then
/// would lay out the whole list for nobody.
///
/// Each stat re-reads at its own interval (`StatID.refreshInterval`) so cheap
/// counters stay responsive without dragging expensive sensor reads along with
/// them — the monitor should not itself be a meaningful load.
@MainActor
public final class StatsEngine {
    public let menuBarFeed = ReadingFeed()
    public let panelFeed = ReadingFeed()

    /// The last reading of every stat, on screen or not.
    private var readings: [StatID: StatReading] = [:]

    /// The stats drawn in the menu bar row, which are always polled.
    public var menuBarStats: [StatID] = [] {
        didSet {
            guard menuBarStats != oldValue else { return }
            publish()
            if isRunning { refresh(force: false) }
        }
    }

    /// Whether the panel is on screen, and so whether every stat is polled.
    public var isPanelOpen = false {
        didSet {
            guard isPanelOpen != oldValue else { return }
            Log.info("panel \(isPanelOpen ? "opened" : "closed")")
            publish()
            // Everything at once, so related stats (total CPU and its core
            // split) are sampled together and agree with each other.
            if isPanelOpen, isRunning { refresh(force: true) }
        }
    }

    /// Stats whose underlying hardware exists on this Mac, in canonical order.
    public private(set) var availableStats: [StatID] = []

    private var providers: [StatID: StatProvider] = [:]
    private var lastRead: [StatID: Date] = [:]
    private var timer: Timer?
    private let queue = DispatchQueue(label: "com.healthbar.stats", qos: .utility)

    /// Stats that have already logged a read failure, so a broken sensor logs
    /// once instead of every tick.
    private var loggedFailures: Set<StatID> = []

    public init(providers: [StatProvider]) {
        for provider in providers {
            for stat in provider.stats {
                self.providers[stat] = provider
            }
        }

        availableStats = StatID.allCases.filter { stat in
            guard let provider = self.providers[stat] else { return false }
            return provider.isAvailable(stat)
        }

        for stat in availableStats {
            readings[stat] = .unavailable
        }
        publish()
    }

    public var isRunning: Bool { timer != nil }

    public func start() {
        guard timer == nil else { return }
        refresh(force: true)

        // The tick scales with the refresh-rate setting so battery-saver mode
        // actually wakes the run loop less often, rather than waking just as
        // often and discarding the work.
        let tick = 0.5 * RuntimeSettings.refreshMultiplier
        let timer = Timer(timeInterval: tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: false) }
        }
        // .common so the menu bar keeps updating while a menu is tracking.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
    }

    /// Rebuilds the timer after the refresh-rate setting changes.
    public func restart() {
        stop()
        start()
    }

    private func refresh(force: Bool) {
        let now = Date()
        // The refresh-rate setting scales every stat's base interval rather than
        // overriding it, so the relative pacing of cheap vs expensive reads is
        // preserved.
        let multiplier = RuntimeSettings.refreshMultiplier
        let onScreen = isPanelOpen ? availableStats : availableStats.filter(menuBarStats.contains)
        let due = onScreen.filter { stat in
            guard !force else { return true }
            guard let last = lastRead[stat] else { return true }
            return now.timeIntervalSince(last) >= stat.refreshInterval * multiplier
        }
        guard !due.isEmpty else { return }

        for stat in due { lastRead[stat] = now }

        let providers = self.providers
        queue.async { [weak self] in
            var fresh: [StatID: StatReading] = [:]
            for stat in due {
                fresh[stat] = providers[stat]?.read(stat) ?? .unavailable
            }
            Task { @MainActor in
                self?.apply(fresh)
            }
        }
    }

    private func apply(_ fresh: [StatID: StatReading]) {
        for (stat, reading) in fresh {
            readings[stat] = reading
            // A rate with only a baseline: read again on the next tick rather
            // than leaving "…" up for a whole interval.
            if reading == .measuring { lastRead[stat] = nil }
            if !reading.isAvailable, !loggedFailures.contains(stat) {
                loggedFailures.insert(stat)
                Log.warning("stat \(stat.rawValue) unreadable; showing placeholder")
            }
        }
        publish()
    }

    private func publish() {
        menuBarFeed.update(readings.filter { menuBarStats.contains($0.key) })
        if isPanelOpen { panelFeed.update(readings) }
    }
}
