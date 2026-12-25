import Foundation

public final class CPUProvider: StatProvider {
    private let usage = CPUUsage()
    private let lock = NSLock()
    private var latest: CPUUsage.Sample?
    private var sampledAt = Date()

    public init() {
        // Prime the tick counters so the first real read has a baseline.
        _ = usage.sample()
    }

    public var stats: [StatID] {
        [.cpuUsage, .cpuPerformanceCores, .cpuEfficiencyCores]
    }

    public func isAvailable(_ id: StatID) -> Bool {
        switch id {
        case .cpuPerformanceCores, .cpuEfficiencyCores:
            return CPUTopology.current.hasHeterogeneousCores
        default:
            return true
        }
    }

    public func read(_ id: StatID) -> StatReading {
        let result = currentSample()
        guard result.succeeded else { return .unavailable }
        guard let sample = result.sample else { return .measuring }

        switch id {
        case .cpuUsage:
            let topology = CPUTopology.current
            let detail = topology.hasHeterogeneousCores
                ? "\(Format.precisePercent(sample.total)) · P \(Format.percent(sample.performance ?? 0)) · E \(Format.percent(sample.efficiency ?? 0))"
                : Format.precisePercent(sample.total)
            return StatReading(compact: Format.percent(sample.total), detail: detail)

        case .cpuPerformanceCores:
            guard let value = sample.performance else { return .unavailable }
            let count = CPUTopology.current.performanceCoreIndices.count
            return StatReading(
                compact: Format.percent(value),
                detail: "\(Format.precisePercent(value)) across \(count) cores"
            )

        case .cpuEfficiencyCores:
            guard let value = sample.efficiency else { return .unavailable }
            let count = CPUTopology.current.efficiencyCoreIndices.count
            return StatReading(
                compact: Format.percent(value),
                detail: "\(Format.precisePercent(value)) across \(count) cores"
            )

        default:
            return .unavailable
        }
    }

    /// All three stats come from one sample; re-sampling per stat would shrink
    /// the diff window and produce noise. Whichever is read first takes it,
    /// since any subset of them may be on screen.
    private func currentSample() -> (sample: CPUUsage.Sample?, succeeded: Bool) {
        lock.lock(); defer { lock.unlock() }

        let now = Date()
        let age = now.timeIntervalSince(sampledAt)
        if age < 0 || age > RateMeter.maximumInterval {
            // Too old to describe the present: start a new baseline.
            _ = usage.sample()
            latest = nil
            sampledAt = now
        } else if age >= RateMeter.minimumInterval {
            latest = usage.sample()
            sampledAt = now
            return (latest, latest != nil)
        }
        return (latest, true)
    }
}
