import Foundation
import IOKit
import IOKit.ps

public final class BatteryProvider: StatProvider {
    /// Machines with no battery (desktops) hide the battery stats entirely
    /// rather than showing a permanent "–".
    private let batteryPresent: Bool

    public init() {
        batteryPresent = Self.readSmartBattery() != nil
    }

    public var stats: [StatID] {
        [.batteryLevel, .batteryTimeRemaining, .batteryHealth, .batteryCycles, .powerDraw]
    }

    public func isAvailable(_ id: StatID) -> Bool {
        switch id {
        case .powerDraw:
            // Power draw comes from the SMC, which exists with or without a
            // battery.
            return SMC.shared.readValue("PSTR") != nil || batteryPresent
        default:
            return batteryPresent
        }
    }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .batteryLevel: return readLevel()
        case .batteryTimeRemaining: return readTimeRemaining()
        case .batteryHealth: return readHealth()
        case .batteryCycles: return readCycles()
        case .powerDraw: return readPowerDraw()
        default: return .unavailable
        }
    }

    // MARK: - Stats

    private func readLevel() -> StatReading {
        guard let battery = Self.readSmartBattery(),
              let current = battery["CurrentCapacity"] as? Int else { return .unavailable }

        let charging = (battery["IsCharging"] as? Bool) ?? false
        let onAC = (battery["ExternalConnected"] as? Bool) ?? false

        // ASCII "+" rather than a bolt glyph: the menu bar pads values to a
        // fixed character width using figure spaces, which are digit-width, and
        // a symbol of some other width would defeat that. The full state is
        // spelled out in the detail line instead.
        let suffix = charging ? "+" : ""
        let state = charging ? "charging" : (onAC ? "on power adapter" : "on battery")

        return StatReading(compact: "\(current)%\(suffix)", detail: "\(current)% · \(state)")
    }

    private func readTimeRemaining() -> StatReading {
        // IOPS gives the system's own smoothed estimate, which is better than
        // anything derivable from instantaneous amperage.
        let estimate = IOPSGetTimeRemainingEstimate()

        if estimate == kIOPSTimeRemainingUnlimited {
            return StatReading(compact: "AC", detail: "On power adapter")
        }
        if estimate == kIOPSTimeRemainingUnknown {
            return StatReading(compact: "…", detail: "Still calculating")
        }
        return StatReading(
            compact: Format.duration(estimate),
            detail: "\(Format.duration(estimate)) remaining"
        )
    }

    private func readHealth() -> StatReading {
        guard let battery = Self.readSmartBattery() else { return .unavailable }

        // On Apple Silicon "MaxCapacity" is already a percentage, so health has
        // to come from the raw mAh figures — which live in the nested
        // "BatteryData" dictionary, not at the top level.
        let data = battery["BatteryData"] as? [String: Any] ?? [:]
        func capacity(_ key: String) -> Int? {
            (battery[key] as? Int) ?? (data[key] as? Int)
        }

        guard let nominal = capacity("NominalChargeCapacity"),
              let design = capacity("DesignCapacity"), design > 0 else {
            return .unavailable
        }

        let fraction = Double(nominal) / Double(design)
        return StatReading(
            compact: Format.percent(fraction),
            detail: "\(Format.precisePercent(fraction)) · \(nominal) of \(design) mAh"
        )
    }

    private func readCycles() -> StatReading {
        guard let battery = Self.readSmartBattery(),
              let cycles = battery["CycleCount"] as? Int else { return .unavailable }
        return StatReading(compact: "\(cycles)", detail: "\(cycles) charge cycles")
    }

    private func readPowerDraw() -> StatReading {
        // PSTR is the SMC's total system power in watts — it reflects real draw
        // whether running on battery or on the adapter, unlike battery
        // amperage, which reads zero on AC when the battery is full.
        if let watts = SMC.shared.readValue("PSTR"), watts > 0 {
            return StatReading(compact: Format.watts(watts), detail: "\(Format.watts(watts)) system total")
        }

        // Fallback: instantaneous battery power.
        guard let battery = Self.readSmartBattery(),
              let amperage = battery["Amperage"] as? Int,
              let voltage = battery["Voltage"] as? Int else { return .unavailable }

        let watts = abs(Double(amperage) * Double(voltage)) / 1_000_000
        guard watts > 0 else { return .unavailable }
        return StatReading(compact: Format.watts(watts), detail: "\(Format.watts(watts)) from battery")
    }

    // MARK: - IORegistry

    private static func readSmartBattery() -> [String: Any]? {
        let service = IOServiceGetMatchingService(
            kIOMainPortDefault, IOServiceMatching("AppleSmartBattery")
        )
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = properties?.takeRetainedValue() as? [String: Any] else { return nil }
        return dictionary
    }
}
