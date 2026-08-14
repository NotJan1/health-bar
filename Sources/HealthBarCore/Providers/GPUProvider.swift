import Foundation
import IOKit

/// GPU utilization from the accelerator's own performance counters.
///
/// There is no public API for GPU load, but `IOAccelerator` services publish a
/// `PerformanceStatistics` dictionary containing "Device Utilization %", which
/// is readable without elevated privileges. If a chip doesn't publish it, the
/// stat reports unavailable and is hidden from the picker rather than blocking
/// anything else (Assumption A2).
public final class GPUProvider: StatProvider {
    private let utilizationAvailable: Bool

    public init() {
        utilizationAvailable = Self.readStatistics()?.utilization != nil
    }

    public var stats: [StatID] { [.gpuUsage] }

    public func isAvailable(_ id: StatID) -> Bool {
        id == .gpuUsage && utilizationAvailable
    }

    public func read(_ id: StatID) -> StatReading {
        guard id == .gpuUsage, let statistics = Self.readStatistics(),
              let utilization = statistics.utilization else { return .unavailable }

        let fraction = utilization / 100
        var detail = Format.precisePercent(fraction)
        if let memory = statistics.inUseMemory, memory > 0 {
            detail += " · \(Format.memory(memory)) in use"
        }
        return StatReading(compact: Format.percent(fraction), detail: detail)
    }

    private static func readStatistics() -> (utilization: Double?, inUseMemory: Double?)? {
        var iterator = io_iterator_t()
        let matching = IOServiceMatching("IOAccelerator")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        while case let accelerator = IOIteratorNext(iterator), accelerator != 0 {
            defer { IOObjectRelease(accelerator) }

            guard let statistics = IORegistryEntryCreateCFProperty(
                accelerator, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? [String: Any] else { continue }

            // "Device Utilization %" is the whole-GPU figure; the renderer and
            // tiler counters describe individual stages of the pipeline.
            let utilization = (statistics["Device Utilization %"] as? NSNumber)?.doubleValue
                ?? (statistics["GPU Core Utilization %"] as? NSNumber)?.doubleValue
                ?? (statistics["Renderer Utilization %"] as? NSNumber)?.doubleValue

            let memory = (statistics["In use system memory"] as? NSNumber)?.doubleValue

            if utilization != nil || memory != nil {
                return (utilization, memory)
            }
        }
        return nil
    }
}
