import SwiftUI
import AppKit
import HealthBarCore

/// The compact row shown in the menu bar itself.
///
/// Menu bar width is finite and shared with every other app, so the row shows
/// an abbreviated label plus the value per stat and caps how many it will draw
/// (see the "row too narrow" edge case) rather than pushing other items off.
struct MenuBarLabel: View {
    @ObservedObject var feed: ReadingFeed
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
                .accessibilityLabel("Health Bar")
        } else {
            // A drawn image, not Text: MenuBarExtra ignores .frame and
            // .monospacedDigit on its label, so text-based layout resized the
            // status item every time a digit changed and nudged neighbouring
            // menu bar items. See MenuBarRow.image(readings:).
            Image(nsImage: row.image(readings: { feed.reading(for: $0).compactText }))
                .accessibilityLabel(row.spoken { feed.reading(for: $0).compactText })
        }
    }

    private var row: MenuBarRow {
        MenuBarRow(
            stats: preferences.menuBarStats,
            limit: settings.maxMenuBarStats,
            showLabels: settings.showStatLabels,
            separatorGlyph: settings.separator.glyph,
            spacing: settings.menuBarStatSpacing,
            fontSize: settings.menuBarFontSize
        )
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
