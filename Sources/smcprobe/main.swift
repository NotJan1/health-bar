import Foundation
import HealthBarCore

// Phase 1 verification tool. Dumps what this specific Mac's SMC actually
// exposes, so the sensor layer can be built against measured reality rather
// than a guessed per-generation key table.
//
//   smcprobe          full dump
//   smcprobe load     identify CPU sensors by correlating with a CPU load
//   smcprobe keys T   dump every key with the given prefix

let mode = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dump"

func nonZeroKeys(prefix: String) -> [(key: String, type: String, value: Double)] {
    SMC.shared.allKeys()
        .filter { $0.hasPrefix(prefix) }
        .compactMap { key in
            guard let raw = SMC.shared.readRaw(key),
                  let value = SMC.decode(bytes: raw.bytes, type: raw.type),
                  value != 0 else { return nil }
            return (key, raw.type, value)
        }
}

switch mode {

case "load":
    // Correlate temperature sensors with a synthetic CPU load. Sensors that
    // climb are on the CPU die; the rest are elsewhere on the board.
    print("Sampling idle temperatures…")
    let before = Dictionary(uniqueKeysWithValues: nonZeroKeys(prefix: "T").map { ($0.key, $0.value) })

    print("Loading all \(CPUTopology.current.logicalCPUCount) cores for 20s…")
    let stop = ManagedAtomicFlag()
    for _ in 0..<CPUTopology.current.logicalCPUCount {
        Thread.detachNewThread {
            var x = 1.0
            while !stop.value { x = (x * 1.0000001).truncatingRemainder(dividingBy: 100_000) + 1 }
            _ = x
        }
    }
    Thread.sleep(forTimeInterval: 20)

    let after = Dictionary(uniqueKeysWithValues: nonZeroKeys(prefix: "T").map { ($0.key, $0.value) })
    stop.value = true

    let deltas = after.compactMap { key, now -> (String, Double, Double)? in
        guard let then = before[key] else { return nil }
        return (key, then, now - then)
    }.sorted { $0.2 > $1.2 }

    print("\n--- temperature rise under CPU load (top 30) ---")
    for (key, idle, delta) in deltas.prefix(30) {
        print(String(format: "  %@  idle=%6.2f  Δ=%+6.2f", key, idle, delta))
    }
    print("\n--- least affected (bottom 10) ---")
    for (key, idle, delta) in deltas.suffix(10) {
        print(String(format: "  %@  idle=%6.2f  Δ=%+6.2f", key, idle, delta))
    }

case "verify":
    // Phase 1 done-condition: real temperature / fan / P-E-split values,
    // sampled live from this Mac.
    print("chip: \(SystemInfo.chipBrand)  (\(SystemInfo.hardwareModel))")

    let sensors = SMCSensors.shared
    print("\nsensor keys discovered for this chip:")
    print("  CPU temp: \(sensors.cpuTemperatureKeys.count) keys  \(sensors.cpuTemperatureKeys.prefix(6).joined(separator: " "))…")
    print("  GPU temp: \(sensors.gpuTemperatureKeys.count) keys  \(sensors.gpuTemperatureKeys.prefix(6).joined(separator: " "))…")
    print("  Battery:  \(sensors.batteryTemperatureKeys.count) keys  \(sensors.batteryTemperatureKeys.joined(separator: " "))")
    print("  Fans:     \(sensors.fanKeys.count) keys  \(sensors.fanKeys.joined(separator: " "))")

    let cpu = CPUUsage()
    _ = cpu.sample() // prime the tick counters

    print("\nlive samples (5 × 1s):")
    for _ in 0..<5 {
        Thread.sleep(forTimeInterval: 1)
        guard let usage = cpu.sample() else { continue }

        let cpuTemp = sensors.cpuTemperature().map { String(format: "%.1f°C", $0) } ?? "–"
        let gpuTemp = sensors.gpuTemperature().map { String(format: "%.1f°C", $0) } ?? "–"
        let batTemp = sensors.batteryTemperature().map { String(format: "%.1f°C", $0) } ?? "–"
        let fans = sensors.hasFans
            ? sensors.fanSpeeds().map { String(format: "%.0f rpm", $0) }.joined(separator: ", ")
            : "– (fanless)"
        let pCore = usage.performance.map { String(format: "%.0f%%", $0 * 100) } ?? "–"
        let eCore = usage.efficiency.map { String(format: "%.0f%%", $0 * 100) } ?? "–"

        print(String(
            format: "  cpu %5.1f%%  (P %@ / E %@)   cpuTemp %@   gpuTemp %@   batt %@   fan %@",
            usage.total * 100, pCore, eCore, cpuTemp, gpuTemp, batTemp, fans
        ))
    }

case "keys":
    let prefix = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : ""
    let found = nonZeroKeys(prefix: prefix)
    print("--- \(found.count) non-zero keys with prefix \"\(prefix)\" ---")
    for entry in found {
        print(String(format: "  %@  type=%@  value=%12.4f", entry.key, entry.type, entry.value))
    }

default:
    print("=== Layout check ===")
    print("SMCParamStruct stride: \(SMCProbe.paramStructStride) (expected 80)")

    print("\n=== Chip ===")
    print("brand:   \(SystemInfo.chipBrand)")
    print("model:   \(SystemInfo.hardwareModel)")
    print("arch:    \(SystemInfo.isAppleSilicon ? "Apple Silicon" : "Intel")")

    print("\n=== CPU topology ===")
    let topo = CPUTopology.current
    print("total logical CPUs: \(topo.logicalCPUCount)")
    print("P-core indices: \(topo.performanceCoreIndices)")
    print("E-core indices: \(topo.efficiencyCoreIndices)")
    print("source: \(topo.source)")

    print("\n=== SMC ===")
    guard SMC.shared.isAvailable else {
        print("!! SMC connection FAILED — no AppleSMC service or IOServiceOpen denied")
        exit(1)
    }
    print("connection: OK")

    guard let count = SMC.shared.keyCount() else {
        print("!! could not read #KEY")
        exit(1)
    }
    print("key count: \(count)")
    print("enumerated: \(SMC.shared.allKeys().count)")

    for prefix in ["T", "F", "P", "V", "I", "B"] {
        let found = nonZeroKeys(prefix: prefix)
        print("\n--- prefix \"\(prefix)\": \(found.count) non-zero keys ---")
        for entry in found.prefix(20) {
            print(String(format: "  %@  type=%@  value=%12.4f", entry.key, entry.type, entry.value))
        }
        if found.count > 20 { print("  … \(found.count - 20) more (use: smcprobe keys \(prefix))") }
    }
}

/// Minimal thread-safe flag; avoids pulling in swift-atomics for a probe tool.
final class ManagedAtomicFlag {
    private let lock = NSLock()
    private var storage = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return storage }
        set { lock.lock(); storage = newValue; lock.unlock() }
    }
}
