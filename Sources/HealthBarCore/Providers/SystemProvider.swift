import Foundation
import Darwin

public final class SystemProvider: StatProvider {
    private let processes = ProcessSampler()

    public init() {}

    public var stats: [StatID] { [.uptime, .thermalState, .topProcessCPU, .topProcessMemory] }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .uptime: return readUptime()
        case .thermalState: return readThermalState()
        case .topProcessCPU: return readTopCPU()
        case .topProcessMemory: return readTopMemory()
        default: return .unavailable
        }
    }

    private func readUptime() -> StatReading {
        guard let booted = SystemInfo.bootTime else { return .unavailable }
        let seconds = Date().timeIntervalSince(booted)

        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short

        return StatReading(
            compact: Format.duration(seconds),
            detail: "\(Format.duration(seconds)) · booted \(formatter.string(from: booted))"
        )
    }

    private func readThermalState() -> StatReading {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return StatReading(compact: "OK", detail: "Nominal")
        case .fair: return StatReading(compact: "Fair", detail: "Fair — slightly elevated")
        case .serious: return StatReading(compact: "Hot", detail: "Serious — performance is being reduced")
        case .critical: return StatReading(compact: "CRIT", detail: "Critical — heavy thermal throttling")
        @unknown default: return .unavailable
        }
    }

    private func readTopCPU() -> StatReading {
        guard let snapshot = processes.sample() else { return .unavailable }
        // CPU share needs two samples. Until then every process ties at 0%, and
        // naming whichever sorted first would be noise.
        guard let top = snapshot.byCPU?.first else { return .measuring }
        let percent = String(format: "%.0f%%", top.cpuFraction * 100)
        return StatReading(
            compact: "\(Format.truncate(top.name, to: 10)) \(percent)",
            detail: "\(top.name) · \(percent) CPU"
        )
    }

    private func readTopMemory() -> StatReading {
        guard let top = processes.sample()?.byMemory.first else { return .unavailable }
        return StatReading(
            compact: "\(Format.truncate(top.name, to: 10)) \(Format.memory(top.residentBytes))",
            detail: "\(top.name) · \(Format.memory(top.residentBytes))"
        )
    }
}

/// Samples CPU time and resident size via `libproc`, for the user's own
/// processes only.
///
/// The kernel refuses `PROC_PIDTASKALLINFO` for processes owned by anyone else
/// unless the caller is root, so WindowServer, kernel_task and other system
/// processes can never appear here. The stat titles say "Your" for that reason.
///
/// CPU time counters are cumulative, so a process's CPU share is only
/// meaningful against the previous sample. Percentages are share-of-one-core,
/// matching how Activity Monitor reports them (so a process can exceed 100%).
final class ProcessSampler {
    struct ProcessInfoEntry {
        let pid: pid_t
        let name: String
        let cpuFraction: Double
        let residentBytes: Double
    }

    struct Snapshot {
        /// Nil until there are two samples to compare.
        let byCPU: [ProcessInfoEntry]?
        let byMemory: [ProcessInfoEntry]
    }

    private let lock = NSLock()
    private var previousCPUTime: [pid_t: UInt64] = [:]
    private var previousSampleTime: Date?
    private var cached: Snapshot?

    /// `proc_taskinfo` reports CPU time in mach absolute time units, not
    /// nanoseconds. On Apple Silicon those tick at ~24 MHz, so treating them as
    /// nanoseconds under-reports CPU by ~41x.
    private static let machTimeToSeconds: Double = {
        var timebase = mach_timebase_info_data_t()
        guard mach_timebase_info(&timebase) == KERN_SUCCESS, timebase.denom > 0 else {
            return 1.0 / 1_000_000_000
        }
        return Double(timebase.numer) / Double(timebase.denom) / 1_000_000_000
    }()

    /// Re-sampling more often than this just burns CPU walking the process
    /// table; both top-process stats share the result.
    private let minimumInterval: TimeInterval = 2.5
    /// The second sample may come sooner, so the first real answer isn't held up.
    private let firstInterval: TimeInterval = 0.9

    func sample() -> Snapshot? {
        lock.lock(); defer { lock.unlock() }

        let now = Date()
        var elapsed = previousSampleTime.map { now.timeIntervalSince($0) } ?? 0
        // A baseline from before a sleep, or from when nothing was asking,
        // says nothing about the present. Start over.
        if elapsed < 0 || elapsed > RateMeter.maximumInterval {
            previousCPUTime = [:]
            previousSampleTime = nil
            cached = nil
            elapsed = 0
        }
        if previousSampleTime != nil {
            let wait = cached?.byCPU == nil ? firstInterval : minimumInterval
            if elapsed < wait { return cached }
        }

        let pidCount = proc_listallpids(nil, 0)
        guard pidCount > 0 else { return cached }

        var pids = [pid_t](repeating: 0, count: Int(pidCount) + 32)
        let byteSize = Int32(pids.count * MemoryLayout<pid_t>.size)
        let returned = proc_listallpids(&pids, byteSize)
        guard returned > 0 else { return cached }

        var currentCPUTime: [pid_t: UInt64] = [:]
        var entries: [ProcessInfoEntry] = []

        for pid in pids.prefix(Int(returned)) where pid > 0 {
            var info = proc_taskallinfo()
            let size = Int32(MemoryLayout<proc_taskallinfo>.size)
            // Fails for processes we can't inspect; those are simply skipped.
            guard proc_pidinfo(pid, PROC_PIDTASKALLINFO, 0, &info, size) == size else { continue }

            let cpuTime = info.ptinfo.pti_total_user + info.ptinfo.pti_total_system
            currentCPUTime[pid] = cpuTime

            var fraction = 0.0
            if elapsed > 0, let previous = previousCPUTime[pid], cpuTime >= previous {
                let cpuSeconds = Double(cpuTime - previous) * Self.machTimeToSeconds
                fraction = cpuSeconds / elapsed
            }

            let name = withUnsafeBytes(of: info.pbsd.pbi_name) { raw -> String in
                String(cString: raw.baseAddress!.assumingMemoryBound(to: CChar.self))
            }
            let comm = withUnsafeBytes(of: info.pbsd.pbi_comm) { raw -> String in
                String(cString: raw.baseAddress!.assumingMemoryBound(to: CChar.self))
            }

            entries.append(ProcessInfoEntry(
                pid: pid,
                name: name.isEmpty ? comm : name,
                cpuFraction: fraction,
                residentBytes: Double(info.ptinfo.pti_resident_size)
            ))
        }

        previousCPUTime = currentCPUTime
        previousSampleTime = now

        guard !entries.isEmpty else { return cached }

        let snapshot = Snapshot(
            byCPU: elapsed > 0
                ? Array(entries.sorted { $0.cpuFraction > $1.cpuFraction }.prefix(5))
                : nil,
            byMemory: Array(entries.sorted { $0.residentBytes > $1.residentBytes }.prefix(5))
        )
        cached = snapshot
        return snapshot
    }
}
