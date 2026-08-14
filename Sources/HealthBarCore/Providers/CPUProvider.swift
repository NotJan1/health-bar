import Foundation

public final class CPUProvider: StatProvider {
    private let usage = CPUUsage()
    private let lock = NSLock()
    private var latest: CPUUsage.Sample?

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
        lock.lock()
        // All three stats come from one sample; re-sampling per stat would
        // shrink the diff window and produce noise.
        if id == .cpuUsage || latest == nil {
            if let sample = usage.sample() { latest = sample }
        }
        let sample = latest
        lock.unlock()

        guard let sample else { return .unavailable }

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
}
