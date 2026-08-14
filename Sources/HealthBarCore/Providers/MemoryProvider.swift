import Foundation
import Darwin

public final class MemoryProvider: StatProvider {
    public init() {}

    public var stats: [StatID] { [.memoryUsed, .memoryPressure, .swapUsed] }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .memoryUsed: return readMemoryUsed()
        case .memoryPressure: return readPressure()
        case .swapUsed: return readSwap()
        default: return .unavailable
        }
    }

    // MARK: - Used

    private func readMemoryUsed() -> StatReading {
        guard let vm = Self.vmStatistics() else { return .unavailable }

        let pageSize = Double(vm_kernel_page_size)
        let total = Double(SystemInfo.physicalMemory)

        // Matches Activity Monitor's "Memory Used" = App Memory + Wired +
        // Compressed, where App Memory is internal pages less the purgeable
        // ones the kernel can reclaim on demand.
        let appMemory = Double(vm.internal_page_count) - Double(vm.purgeable_count)
        let wired = Double(vm.wire_count)
        let compressed = Double(vm.compressor_page_count)
        let used = (appMemory + wired + compressed) * pageSize

        guard total > 0 else { return .unavailable }
        let fraction = used / total

        return StatReading(
            compact: Format.percent(fraction),
            detail: "\(Format.memory(used)) of \(Format.memory(total)) · \(Format.memory(total - used)) free"
        )
    }

    // MARK: - Pressure

    private func readPressure() -> StatReading {
        // kern.memorystatus_vm_pressure_level: 1 normal, 2 warning, 4 critical.
        guard let level = SystemInfo.sysctlInt32("kern.memorystatus_vm_pressure_level") else {
            return .unavailable
        }

        switch level {
        case 1: return StatReading(compact: "OK", detail: "Normal")
        case 2: return StatReading(compact: "WARN", detail: "Warning — memory is under pressure")
        case 4: return StatReading(compact: "CRIT", detail: "Critical — the system is swapping heavily")
        default: return StatReading(compact: "?", detail: "Unknown (level \(level))")
        }
    }

    // MARK: - Swap

    private func readSwap() -> StatReading {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return .unavailable }

        let used = Double(usage.xsu_used)
        let total = Double(usage.xsu_total)
        return StatReading(
            compact: Format.memory(used),
            detail: total > 0 ? "\(Format.memory(used)) of \(Format.memory(total))" : Format.memory(used)
        )
    }

    // MARK: - Helpers

    static func vmStatistics() -> vm_statistics64_data_t? {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )

        let result = withUnsafeMutablePointer(to: &stats) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { reboundPointer in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, reboundPointer, &count)
            }
        }
        return result == KERN_SUCCESS ? stats : nil
    }
}
