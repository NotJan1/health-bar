import Foundation

/// Every stat the app can show. The raw values are the persistence keys, so
/// renaming a case is a breaking change to saved preferences.
public enum StatID: String, CaseIterable, Codable, Sendable {
    case cpuUsage
    case cpuPerformanceCores
    case cpuEfficiencyCores
    case cpuTemperature
    case gpuUsage
    case gpuTemperature
    case memoryUsed
    case memoryPressure
    case swapUsed
    case diskFree
    case diskRead
    case diskWrite
    case networkDown
    case networkUp
    case fanSpeed
    case batteryLevel
    case batteryTimeRemaining
    case batteryHealth
    case batteryCycles
    case powerDraw
    case thermalState
    case uptime
    case topProcessCPU
    case topProcessMemory

    public var title: String {
        switch self {
        case .cpuUsage: return "CPU Usage"
        case .cpuPerformanceCores: return "CPU P-Cores"
        case .cpuEfficiencyCores: return "CPU E-Cores"
        case .cpuTemperature: return "CPU Temperature"
        case .gpuUsage: return "GPU Usage"
        case .gpuTemperature: return "GPU Temperature"
        case .memoryUsed: return "Memory Used"
        case .memoryPressure: return "Memory Pressure"
        case .swapUsed: return "Swap Used"
        case .diskFree: return "Disk Free"
        case .diskRead: return "Disk Read"
        case .diskWrite: return "Disk Write"
        case .networkDown: return "Network Down"
        case .networkUp: return "Network Up"
        case .fanSpeed: return "Fan Speed"
        case .batteryLevel: return "Battery"
        case .batteryTimeRemaining: return "Battery Time"
        case .batteryHealth: return "Battery Health"
        case .batteryCycles: return "Battery Cycles"
        case .powerDraw: return "Power Draw"
        case .thermalState: return "Thermal State"
        case .uptime: return "Uptime"
        case .topProcessCPU: return "Your Top Process (CPU)"
        case .topProcessMemory: return "Your Top Process (RAM)"
        }
    }

    /// SF Symbol shown beside the stat in the expanded view.
    public var symbol: String {
        switch self {
        case .cpuUsage, .cpuPerformanceCores, .cpuEfficiencyCores: return "cpu"
        case .cpuTemperature, .gpuTemperature: return "thermometer.medium"
        case .gpuUsage: return "display"
        case .memoryUsed, .memoryPressure, .swapUsed: return "memorychip"
        case .diskFree, .diskRead, .diskWrite: return "internaldrive"
        case .networkDown: return "arrow.down.circle"
        case .networkUp: return "arrow.up.circle"
        case .fanSpeed: return "fan"
        case .batteryLevel, .batteryTimeRemaining, .batteryHealth, .batteryCycles:
            return "battery.100"
        case .powerDraw: return "bolt"
        case .thermalState: return "flame"
        case .uptime: return "clock"
        case .topProcessCPU, .topProcessMemory: return "list.bullet"
        }
    }

    /// The widest value this stat can render in the menu bar.
    ///
    /// Values are left-padded with figure spaces to this many characters, which
    /// keeps a stat's slot the same width whether it reads "9%" or "100%".
    /// Measuring these samples also pins the whole row's width, so stats whose
    /// values are letters rather than digits — and so are not digit-width —
    /// still cannot stretch the row and nudge neighbouring menu bar items.
    public var menuBarWidestValue: String {
        switch self {
        case .cpuUsage, .cpuPerformanceCores, .cpuEfficiencyCores,
             .gpuUsage, .memoryUsed, .batteryHealth:
            return "100%"
        case .cpuTemperature, .gpuTemperature:
            return "100°"
        case .memoryPressure:
            return "WARN"
        case .thermalState:
            return "CRIT"
        case .swapUsed:
            return "1023 MB"
        case .diskFree:
            return "999 MB" // M is wider than G
        case .diskRead, .diskWrite:
            return "12.3 MB/s"
        case .networkDown, .networkUp:
            return "12.3 Mbps"
        case .fanSpeed:
            return "9999 rpm"
        case .batteryLevel:
            return "100%+"
        case .batteryTimeRemaining:
            return "23h 59m"
        case .batteryCycles:
            return "9999"
        case .powerDraw:
            // A MacBook Pro under load draws over 100 W, so three digits.
            return "100.9 W"
        case .uptime:
            return "999d 23h"
        case .topProcessCPU:
            // Process names are truncated to 10 characters by SystemProvider.
            return "MMMMMMMMMM 100%"
        case .topProcessMemory:
            return "MMMMMMMMMM 999 MB"
        }
    }

    /// Character width of this stat's menu bar slot.
    public var menuBarSlot: Int { menuBarWidestValue.count }

    public var category: StatCategory {
        switch self {
        case .cpuUsage, .cpuPerformanceCores, .cpuEfficiencyCores, .cpuTemperature:
            return .processor
        case .gpuUsage, .gpuTemperature:
            return .graphics
        case .memoryUsed, .memoryPressure, .swapUsed:
            return .memory
        case .diskFree, .diskRead, .diskWrite:
            return .disk
        case .networkDown, .networkUp:
            return .network
        case .fanSpeed, .thermalState:
            return .thermal
        case .batteryLevel, .batteryTimeRemaining, .batteryHealth, .batteryCycles, .powerDraw:
            return .power
        case .uptime, .topProcessCPU, .topProcessMemory:
            return .system
        }
    }

    /// How often to re-read, in seconds. Cheap counters refresh every second;
    /// throughput and hardware sensors are slower and noisier, so they refresh
    /// less often to keep the monitor itself off the CPU.
    public var refreshInterval: TimeInterval {
        switch self {
        case .cpuUsage, .cpuPerformanceCores, .cpuEfficiencyCores,
             .memoryUsed, .memoryPressure:
            return 1
        case .networkDown, .networkUp, .diskRead, .diskWrite:
            return 2
        case .cpuTemperature, .gpuTemperature, .gpuUsage, .fanSpeed,
             .powerDraw, .thermalState, .swapUsed, .topProcessCPU, .topProcessMemory:
            return 3
        case .diskFree, .uptime, .batteryLevel, .batteryTimeRemaining:
            return 5
        case .batteryHealth, .batteryCycles:
            return 60
        }
    }
}

public enum StatCategory: String, CaseIterable, Sendable {
    case processor = "Processor"
    case graphics = "Graphics"
    case memory = "Memory"
    case disk = "Disk"
    case network = "Network"
    case thermal = "Thermal"
    case power = "Power"
    case system = "System"
}

/// One reading of one stat.
public struct StatReading: Equatable, Sendable {
    /// Short form for the menu bar, e.g. "42%". Nil when unreadable (R6).
    public let compact: String?
    /// Longer form for the expanded view, e.g. "9.8 GB of 16 GB".
    public let detail: String?

    public init(compact: String?, detail: String? = nil) {
        self.compact = compact
        self.detail = detail ?? compact
    }

    /// The neutral placeholder used when a sensor read fails (R6).
    public static let unavailable = StatReading(compact: nil, detail: nil)

    /// The stat works, but it is a rate and only has its first sample so far.
    public static let measuring = StatReading(compact: "…", detail: "Measuring…")

    public var compactText: String { compact ?? "–" }
    public var detailText: String { detail ?? "–" }
    public var isAvailable: Bool { compact != nil }
}
