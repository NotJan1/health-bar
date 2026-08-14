import Foundation
import IOKit

/// Which logical CPU indices are performance cores and which are efficiency
/// cores.
///
/// The mapping is read from the IODeviceTree (`/cpus/cpu@N` exposes
/// `cluster-type` = "P"/"E" and `logical-cpu-id`), which is exact and works on
/// any Apple Silicon generation without a hardcoded table. If that read fails
/// we fall back to the `hw.perflevelN` sysctls plus the observed convention
/// that efficiency cores occupy the low indices.
public struct CPUTopology {
    public let logicalCPUCount: Int
    public let performanceCoreIndices: [Int]
    public let efficiencyCoreIndices: [Int]
    /// How the mapping was obtained — useful for the Phase 1 sanity check.
    public let source: String

    public static let current: CPUTopology = load()

    public var hasHeterogeneousCores: Bool {
        !performanceCoreIndices.isEmpty && !efficiencyCoreIndices.isEmpty
    }

    private static func load() -> CPUTopology {
        let total = SystemInfo.sysctlInt("hw.logicalcpu") ?? 1

        if let fromTree = loadFromDeviceTree(total: total) { return fromTree }

        // Fallback: perflevel0 is the fastest level, perflevel1 the slowest.
        let performance = SystemInfo.sysctlInt("hw.perflevel0.logicalcpu") ?? total
        let efficiency = SystemInfo.sysctlInt("hw.perflevel1.logicalcpu") ?? 0
        guard efficiency > 0 else {
            return CPUTopology(
                logicalCPUCount: total,
                performanceCoreIndices: Array(0..<total),
                efficiencyCoreIndices: [],
                source: "sysctl (homogeneous)"
            )
        }
        return CPUTopology(
            logicalCPUCount: total,
            performanceCoreIndices: Array(efficiency..<min(efficiency + performance, total)),
            efficiencyCoreIndices: Array(0..<efficiency),
            source: "sysctl perflevel (assumed E-first ordering)"
        )
    }

    private static func loadFromDeviceTree(total: Int) -> CPUTopology? {
        var iterator = io_iterator_t()
        let matching = IOServiceMatching("IOPlatformDevice")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var performance: [Int] = []
        var efficiency: [Int] = []

        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }

            guard let typeData = IORegistryEntryCreateCFProperty(
                entry, "cluster-type" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? Data else { continue }

            guard let idNumber = IORegistryEntryCreateCFProperty(
                entry, "logical-cpu-id" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber else { continue }

            // The property is a null-terminated single character: "P" or "E".
            let type = String(decoding: typeData.prefix(1), as: UTF8.self)
            let index = idNumber.intValue

            switch type {
            case "P": performance.append(index)
            case "E": efficiency.append(index)
            default: break
            }
        }

        guard performance.count + efficiency.count == total, total > 0 else { return nil }

        return CPUTopology(
            logicalCPUCount: total,
            performanceCoreIndices: performance.sorted(),
            efficiencyCoreIndices: efficiency.sorted(),
            source: "IODeviceTree cluster-type"
        )
    }
}
