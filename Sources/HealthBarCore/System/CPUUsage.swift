import Foundation
import Darwin

/// Per-core CPU load from `host_processor_info`, split into performance and
/// efficiency clusters using `CPUTopology`.
///
/// The kernel reports cumulative tick counters, so a sample is only meaningful
/// relative to the previous one; the first `sample()` after init returns nil.
public final class CPUUsage {
    public struct Sample {
        /// 0…1 across all cores.
        public let total: Double
        /// 0…1 per logical core, indexed as the kernel reports them.
        public let perCore: [Double]
        /// 0…1 averaged over performance cores, nil on homogeneous chips.
        public let performance: Double?
        /// 0…1 averaged over efficiency cores, nil on homogeneous chips.
        public let efficiency: Double?
    }

    private var previousTicks: [[UInt32]] = []
    private let lock = NSLock()

    public init() {}

    public func sample() -> Sample? {
        lock.lock(); defer { lock.unlock() }

        guard let ticks = readTicks() else { return nil }
        defer { previousTicks = ticks }

        guard previousTicks.count == ticks.count, !previousTicks.isEmpty else { return nil }

        var perCore: [Double] = []
        var busyTotal = 0.0
        var allTotal = 0.0

        for (index, current) in ticks.enumerated() {
            let previous = previousTicks[index]
            // CPU_STATE_USER, SYSTEM, IDLE, NICE
            let deltas = zip(current, previous).map { Double($0 &- $1) }
            let used = deltas[Int(CPU_STATE_USER)] + deltas[Int(CPU_STATE_SYSTEM)] + deltas[Int(CPU_STATE_NICE)]
            let idle = deltas[Int(CPU_STATE_IDLE)]
            let total = used + idle

            perCore.append(total > 0 ? used / total : 0)
            busyTotal += used
            allTotal += total
        }

        let topology = CPUTopology.current
        func average(_ indices: [Int]) -> Double? {
            let values = indices.compactMap { $0 < perCore.count ? perCore[$0] : nil }
            guard !values.isEmpty else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }

        return Sample(
            total: allTotal > 0 ? busyTotal / allTotal : 0,
            perCore: perCore,
            performance: topology.hasHeterogeneousCores ? average(topology.performanceCoreIndices) : nil,
            efficiency: topology.hasHeterogeneousCores ? average(topology.efficiencyCoreIndices) : nil
        )
    }

    private func readTicks() -> [[UInt32]]? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(
            mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount
        )
        guard result == KERN_SUCCESS, let info else { return nil }
        defer {
            vm_deallocate(
                mach_task_self_,
                vm_address_t(UInt(bitPattern: info)),
                vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)
            )
        }

        let states = Int(CPU_STATE_MAX)
        return (0..<Int(count)).map { core in
            (0..<states).map { state in UInt32(bitPattern: info[core * states + state]) }
        }
    }
}
