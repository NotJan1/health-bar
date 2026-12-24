import Foundation

/// Static facts about the machine, read once.
public enum SystemInfo {
    public static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    public static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    public static func sysctlInt32(_ name: String) -> Int32? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return value
    }

    /// When the Mac last started.
    ///
    /// Not derived from `ProcessInfo.systemUptime`: that clock stops while the
    /// machine sleeps, so on a laptop it reported 5 days up when the last boot
    /// was 38 days ago.
    public static var bootTime: Date? {
        var value = timeval()
        var size = MemoryLayout<timeval>.size
        guard sysctlbyname("kern.boottime", &value, &size, nil, 0) == 0, value.tv_sec > 0 else { return nil }
        return Date(timeIntervalSince1970: Double(value.tv_sec) + Double(value.tv_usec) / 1_000_000)
    }

    /// e.g. "Apple M4"
    public static let chipBrand: String = sysctlString("machdep.cpu.brand_string") ?? "Unknown"

    /// e.g. "Mac16,13" — Apple's internal identifier, not a user-facing name.
    public static let hardwareModel: String = sysctlString("hw.model") ?? "Unknown"

    /// e.g. "MacBook Air".
    ///
    /// Apple Silicon identifiers ("Mac16,13") are opaque — they encode neither
    /// the family nor the screen size, and there is no public API that maps
    /// them. `system_profiler` knows the answer, so this asks it once and
    /// caches the result, which keeps working on chips that don't exist yet
    /// instead of relying on a lookup table that would go stale.
    public static var modelName: String {
        cachedModelName.value ?? hardwareModel
    }

    private static let cachedModelName = Cached<String>()

    /// Resolves `modelName` off the main thread. Called at launch so the value
    /// is ready before anything displays it.
    public static func warmModelName() {
        DispatchQueue.global(qos: .utility).async {
            guard let name = runSystemProfilerModelName() else { return }
            cachedModelName.value = name
        }
    }

    private static func runSystemProfilerModelName() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPHardwareDataType", "-detailLevel", "mini"]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            Log.warning("system_profiler failed: \(error.localizedDescription)")
            return nil
        }

        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let output = String(data: data, encoding: .utf8) else { return nil }
        for line in output.split(separator: "\n") where line.contains("Model Name:") {
            return line.split(separator: ":", maxSplits: 1)
                .last?
                .trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    /// e.g. "16 GB"
    public static var memoryDescription: String {
        Format.memory(Double(physicalMemory))
    }

    public static let isAppleSilicon: Bool = {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }()

    public static let physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
}

/// Small thread-safe box for a value computed once in the background.
final class Cached<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T?

    var value: T? {
        get { lock.lock(); defer { lock.unlock() }; return storage }
        set { lock.lock(); storage = newValue; lock.unlock() }
    }
}

/// Exposes the `SMCParamStruct` size for the Phase 1 layout assertion without
/// making the struct itself public.
public enum SMCProbe {
    public static var paramStructStride: Int { MemoryLayout<SMCParamStruct>.stride }
}
