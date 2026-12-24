import Foundation

/// Compact formatting for the menu bar, where horizontal space is the scarce
/// resource (see the "menu bar too narrow" edge case).
public enum Format {
    /// 0…1 → "42%"
    public static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", (fraction * 100).clamped(to: 0...100))
    }

    /// 0…1 → "42.5%" for the expanded view, where precision is affordable.
    public static func precisePercent(_ fraction: Double) -> String {
        String(format: "%.1f%%", (fraction * 100).clamped(to: 0...100))
    }

    /// Bytes → "9.8 GB". Uses powers of 1000 to match Finder and Activity
    /// Monitor, so cross-checking against them lines up.
    public static func bytes(_ count: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB", "PB"]
        var value = abs(count)
        var index = 0
        // 999.5 rather than 1000: it would round to a fourth digit, which is
        // wider than the menu bar column allows for.
        while value >= 999.5, index < units.count - 1 {
            value /= 1000
            index += 1
        }
        let decimals = (value < 9.95 && index > 0) ? 1 : 0
        return String(format: "%.\(decimals)f %@", value, units[index])
    }

    /// Memory sizes → "16 GB".
    ///
    /// Deliberately powers of 1024, unlike `bytes`. RAM is manufactured and
    /// quoted in binary units, so 17,179,869,184 bytes is the "16 GB" both
    /// Apple and Activity Monitor report — formatting it decimally yields a
    /// baffling "17 GB". macOS labels these units GB rather than GiB, so this
    /// follows suit.
    public static func memory(_ count: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = abs(count)
        var index = 0
        while value >= 1023.5, index < units.count - 1 {
            value /= 1024
            index += 1
        }
        let decimals = (value < 9.95 && index > 2) ? 1 : 0
        return String(format: "%.\(decimals)f %@", value, units[index])
    }

    /// Bytes per second → "1.2 MB/s".
    public static func throughput(_ bytesPerSecond: Double) -> String {
        bytes(bytesPerSecond) + "/s"
    }

    /// Network throughput, which by convention is often quoted in bits rather
    /// than bytes — an ISP's "100 Mbps" is 12.5 MB/s.
    public static func networkThroughput(_ bytesPerSecond: Double) -> String {
        switch RuntimeSettings.networkUnit {
        case .bytes:
            return throughput(bytesPerSecond)
        case .bits:
            let units = ["bps", "Kbps", "Mbps", "Gbps"]
            var value = bytesPerSecond * 8
            var index = 0
            while value >= 999.5, index < units.count - 1 {
                value /= 1000
                index += 1
            }
            let decimals = (value < 9.95 && index > 0) ? 1 : 0
            return String(format: "%.\(decimals)f %@", value, units[index])
        }
    }

    /// Seconds → "3d 4h", "4h 12m", "12m".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60

        if days > 0 { return "\(days)d \(hours)h" }
        if hours > 0 { return "\(hours)h \(minutes)m" }
        return "\(minutes)m"
    }

    /// Compact temperature in the user's chosen unit, e.g. "55°".
    public static func temperature(_ celsius: Double) -> String {
        String(format: "%.0f°", RuntimeSettings.temperatureUnit.convert(fromCelsius: celsius))
    }

    /// Temperature with unit spelled out, e.g. "54.3 °C".
    public static func preciseTemperature(_ celsius: Double) -> String {
        let unit = RuntimeSettings.temperatureUnit
        return String(format: "%.1f %@", unit.convert(fromCelsius: celsius), unit.suffix)
    }

    public static func rpm(_ value: Double) -> String {
        String(format: "%.0f rpm", value)
    }

    public static func watts(_ value: Double) -> String {
        String(format: "%.1f W", value)
    }

    /// U+2007 FIGURE SPACE — by definition the width of a digit, and measured
    /// to be exactly that in the system font (6.9932 pt, identical to "0").
    /// An ordinary space is only 3.16 pt, which is why padding with one still
    /// let the menu bar row change width as values grew.
    public static let figureSpace = "\u{2007}"

    /// Left-pads to `width` characters with figure spaces, right-aligning the
    /// value so its digits keep a constant position and total width.
    public static func padded(_ text: String, to width: Int) -> String {
        let deficit = width - text.count
        guard deficit > 0 else { return text }
        return String(repeating: figureSpace, count: deficit) + text
    }

    /// Trims a process name so one long executable path can't blow out the
    /// menu bar row.
    public static func truncate(_ text: String, to limit: Int) -> String {
        text.count <= limit ? text : String(text.prefix(limit - 1)) + "…"
    }
}

extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
