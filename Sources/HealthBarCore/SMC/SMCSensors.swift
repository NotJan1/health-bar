import Foundation

/// Classifies the SMC keys this particular Mac exposes into the sensor groups
/// the app cares about.
///
/// Apple Silicon SMC keys are undocumented and vary by chip generation, so
/// instead of shipping a per-generation key table this enumerates the chip's
/// own key list at startup and matches by the stable family prefixes:
///
///   Tp** / Te**  processor die sensors (performance / efficiency clusters)
///   Tg**         graphics die sensors
///   Tf**         M3 only: performance cores and graphics (see `group`)
///   TB*T         battery
///   Ts**         chassis "skin" sensors
///   F*Ac         fan actual RPM, FNum fan count
///
/// Verified empirically on an Apple M4 (Mac16,13): a 20-second all-core load
/// raised every `Tp*`/`Te*` sensor by 14–17 °C while `Tg*` stayed flat,
/// confirming the cluster assignment. That machine exposes no `F*` keys at all
/// (it is fanless), which is why fan support degrades to "no fans present"
/// rather than an error.
///
/// Key-family conventions cross-checked against exelban/stats (MIT licensed).
public final class SMCSensors {
    public static let shared = SMCSensors()

    public let cpuTemperatureKeys: [String]
    public let gpuTemperatureKeys: [String]
    public let batteryTemperatureKeys: [String]
    public let fanKeys: [String]

    public var hasFans: Bool { !fanKeys.isEmpty }
    public var hasCPUTemperature: Bool { !cpuTemperatureKeys.isEmpty }
    public var hasGPUTemperature: Bool { !gpuTemperatureKeys.isEmpty }

    /// Plausible range for a silicon die sensor, in °C. Keys outside it are
    /// disconnected sensors or a misread type, and are dropped.
    private static let plausibleRange: ClosedRange<Double> = 10...125

    enum Group { case cpu, gpu }

    /// Which die sensor group a key belongs to, or nil if it is neither.
    ///
    /// The M3 generation is the exception to the prefix rule: it reports its
    /// performance cores as `Tf0*`/`Tf4*` and its graphics as `Tf1*`/`Tf2*`.
    /// Without this an M3 shows only its efficiency cores' temperature and no
    /// GPU temperature. Taken from the key list in exelban/stats, not measured
    /// on an M3, and limited to that chip because `Tf` is unknown elsewhere.
    static func group(of key: String, chip: String) -> Group? {
        if key.hasPrefix("Tp") || key.hasPrefix("Te") { return .cpu }
        if key.hasPrefix("Tg") { return .gpu }
        guard chip.split(separator: " ").contains("M3") else { return nil }
        if key.hasPrefix("Tf0") || key.hasPrefix("Tf4") { return .cpu }
        if key.hasPrefix("Tf1") || key.hasPrefix("Tf2") { return .gpu }
        return nil
    }

    private init() {
        let chip = SystemInfo.chipBrand
        let keys = SMC.shared.allKeys()

        func liveKeys(matching predicate: (String) -> Bool) -> [String] {
            keys.filter(predicate).filter { key in
                guard let value = SMC.shared.readValue(key) else { return false }
                return Self.plausibleRange.contains(value)
            }
        }

        cpuTemperatureKeys = liveKeys { Self.group(of: $0, chip: chip) == .cpu }
        gpuTemperatureKeys = liveKeys { Self.group(of: $0, chip: chip) == .gpu }
        batteryTemperatureKeys = liveKeys { $0.hasPrefix("TB") && $0.hasSuffix("T") }

        // F0Ac, F1Ac, … — "actual" RPM for fan N.
        fanKeys = keys.filter { $0.count == 4 && $0.hasPrefix("F") && $0.hasSuffix("Ac") }
    }

    /// Hottest sensor in a group. Max rather than mean: a single hot cluster is
    /// what actually matters thermally, and averaging over idle cores hides it.
    private func peak(of keys: [String]) -> Double? {
        let values = keys.compactMap { SMC.shared.readValue($0) }
            .filter { Self.plausibleRange.contains($0) }
        return values.max()
    }

    public func cpuTemperature() -> Double? { peak(of: cpuTemperatureKeys) }
    public func gpuTemperature() -> Double? { peak(of: gpuTemperatureKeys) }
    public func batteryTemperature() -> Double? { peak(of: batteryTemperatureKeys) }

    /// RPM for each fan present. Empty on fanless machines.
    public func fanSpeeds() -> [Double] {
        fanKeys.compactMap { SMC.shared.readValue($0) }
    }
}
