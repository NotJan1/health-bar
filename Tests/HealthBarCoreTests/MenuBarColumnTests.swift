import AppKit
import Testing
@testable import HealthBarCore

/// Each stat is drawn in a fixed column as wide as `menuBarWidestValue`.
/// Anything wider runs into the next stat.
@Suite struct MenuBarColumnTests {
    private func width(_ text: String) -> CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private static let extremes: [StatID: [String]] = {
        let sizes = stride(from: 0.0, through: 13, by: 0.01).map { pow(10, $0) }
        // Up to 100 Gbit/s of traffic and 99 TB of disk.
        let rates = sizes.filter { $0 < 1.25e10 }
        return [
            .cpuUsage: ["100%"],
            .cpuTemperature: ["125°", "257°"],
            .thermalState: ["OK", "Fair", "Hot", "CRIT"],
            .memoryPressure: ["OK", "WARN", "CRIT", "?"],
            .batteryLevel: ["100%", "100%+"],
            .batteryTimeRemaining: ["AC", "…"] + stride(from: 0.0, to: 172_800, by: 60).map(Format.duration),
            .uptime: stride(from: 0.0, to: 1_000 * 86_400, by: 3_540).map(Format.duration),
            .swapUsed: sizes.filter { $0 < 1e12 }.map(Format.memory),
            .diskFree: sizes.map(Format.bytes),
            .diskRead: rates.map(Format.throughput),
            .networkDown: rates.map(Format.networkThroughput),
            .powerDraw: ["240.8 W"],
            .fanSpeed: ["9999 rpm"],
            .topProcessCPU: ["Claude He… 999%"],
            .topProcessMemory: ["Claude He… 1023 MB"]
        ]
    }()

    @Test(arguments: extremes.keys)
    func valuesFitTheirColumn(stat: StatID) throws {
        let values = try #require(Self.extremes[stat])
        let column = width(stat.menuBarWidestValue)
        let widest = try #require(values.max { width($0) < width($1) })
        #expect(width(widest) <= column, "\(stat.rawValue): \"\(widest)\" is wider than \"\(stat.menuBarWidestValue)\"")
    }

    @Test func megabitsFit() {
        // Checked by hand rather than through RuntimeSettings, which is global
        // and would leak into tests running in parallel.
        for value in ["999 Kbps", "9.9 Mbps", "999 Mbps", "99 Gbps"] {
            #expect(width(value) <= width(StatID.networkDown.menuBarWidestValue))
        }
    }
}
