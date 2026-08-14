import SwiftUI
import HealthBarCore

/// The compact row shown in the menu bar itself.
///
/// Menu bar width is finite and shared with every other app, so the row shows
/// an abbreviated label plus the value per stat and caps how many it will draw
/// (see the "row too narrow" edge case) rather than pushing other items off.
struct MenuBarLabel: View {
    @ObservedObject var engine: StatsEngine
    @ObservedObject var preferences: Preferences
    @ObservedObject var settings: AppSettings

    var body: some View {
        // Deliberately one Text rather than an HStack of them: MenuBarExtra
        // does not size a multi-view label to fit its content — it constrains
        // the label and clips everything past the first child, so an HStack row
        // silently shows only the first stat. A single Text is measured
        // correctly and the whole row survives.
        if preferences.menuBarStats.isEmpty {
            Image(systemName: "gauge.with.dots.needle.33percent")
        } else {
            Text(rowText)
                .font(.system(size: settings.menuBarFontSize, weight: .regular).monospacedDigit())
        }
    }

    private var rowText: String {
        let stats = preferences.menuBarStats
        // Beyond this the row starts crowding other menu bar items, so extra
        // stats collapse into a "+N" marker instead of overflowing.
        let shown = stats.prefix(settings.maxMenuBarStats)

        var parts = shown.map { stat in
            let value = engine.reading(for: stat).compactText
            return settings.showStatLabels ? "\(stat.menuBarAbbreviation) \(value)" : value
        }
        let overflow = stats.count - shown.count
        if overflow > 0 { parts.append("+\(overflow)") }

        return parts.joined(separator: settings.separator.text)
    }
}

extension StatID {
    /// Two-or-three character tag so the menu bar row stays readable without
    /// spelling out "CPU Temperature".
    var menuBarAbbreviation: String {
        switch self {
        case .cpuUsage: return "CPU"
        case .cpuPerformanceCores: return "P"
        case .cpuEfficiencyCores: return "E"
        case .cpuTemperature: return "CPU°"
        case .gpuUsage: return "GPU"
        case .gpuTemperature: return "GPU°"
        case .memoryUsed: return "RAM"
        case .memoryPressure: return "PRS"
        case .swapUsed: return "SWP"
        case .diskFree: return "SSD"
        case .diskRead: return "R"
        case .diskWrite: return "W"
        case .networkDown: return "↓"
        case .networkUp: return "↑"
        case .fanSpeed: return "FAN"
        case .batteryLevel: return "BAT"
        case .batteryTimeRemaining: return "⌛"
        case .batteryHealth: return "HLT"
        case .batteryCycles: return "CYC"
        case .powerDraw: return "PWR"
        case .thermalState: return "THM"
        case .uptime: return "UP"
        case .topProcessCPU: return "▲C"
        case .topProcessMemory: return "▲R"
        }
    }
}
