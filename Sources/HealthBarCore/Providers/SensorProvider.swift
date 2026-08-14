import Foundation

/// Temperature and fan stats, backed by the SMC layer proved out in Phase 1.
public final class SensorProvider: StatProvider {
    private let sensors = SMCSensors.shared

    public init() {}

    public var stats: [StatID] { [.cpuTemperature, .gpuTemperature, .fanSpeed] }

    public func isAvailable(_ id: StatID) -> Bool {
        switch id {
        case .cpuTemperature: return sensors.hasCPUTemperature
        case .gpuTemperature: return sensors.hasGPUTemperature
        // Fanless Macs (the M-series Air, for one) expose no fan keys at all.
        // Hiding the stat is more honest than a permanent "–".
        case .fanSpeed: return sensors.hasFans
        default: return false
        }
    }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .cpuTemperature:
            guard let value = sensors.cpuTemperature() else { return .unavailable }
            return StatReading(
                compact: Format.temperature(value),
                detail: "\(Format.preciseTemperature(value)) · peak of \(sensors.cpuTemperatureKeys.count)"
            )

        case .gpuTemperature:
            guard let value = sensors.gpuTemperature() else { return .unavailable }
            return StatReading(
                compact: Format.temperature(value),
                detail: "\(Format.preciseTemperature(value)) · peak of \(sensors.gpuTemperatureKeys.count)"
            )

        case .fanSpeed:
            let speeds = sensors.fanSpeeds()
            guard !speeds.isEmpty else { return .unavailable }
            return StatReading(
                compact: Format.rpm(speeds.max() ?? 0),
                detail: speeds.map(Format.rpm).joined(separator: " · ")
            )

        default:
            return .unavailable
        }
    }
}
