import AppKit
import Foundation
import HealthBarCore

/// Builds the menu bar row's text and decides how wide it should be.
///
/// Separate from the view so the width calculation can be exercised directly
/// with synthetic values, rather than by generating real system load to make a
/// number change digits.
struct MenuBarRow {
    let stats: [StatID]
    let showLabels: Bool
    let separator: String
    let fontSize: Double

    /// Beyond this the row crowds other menu bar items, so the remainder
    /// collapses into a "+N" marker.
    init(stats: [StatID], limit: Int, showLabels: Bool, separator: String, fontSize: Double) {
        let shown = Array(stats.prefix(limit))
        self.stats = shown
        self.overflow = stats.count - shown.count
        self.showLabels = showLabels
        self.separator = separator
        self.fontSize = fontSize
    }

    let overflow: Int

    var font: NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .regular)
    }

    /// Assembles the row from a value per stat, without padding.
    func joined(_ value: (StatID) -> String) -> String {
        var parts = stats.map { stat in
            showLabels ? "\(stat.menuBarAbbreviation) \(value(stat))" : value(stat)
        }
        if overflow > 0 { parts.append("+\(overflow)") }
        return parts.joined(separator: separator)
    }

    /// Live values, each padded to its slot so digits keep a fixed position.
    func text(readings: (StatID) -> String) -> String {
        joined { stat in Format.padded(readings(stat), to: stat.menuBarSlot) }
    }

    /// The row with every stat at its widest possible value. Measured, never
    /// displayed — it fixes the width.
    var widestText: String {
        joined { $0.menuBarWidestValue }
    }

    func width(of string: String) -> CGFloat {
        ceil((string as NSString).size(withAttributes: [.font: font]).width)
    }

    var width: CGFloat { width(of: widestText) }

    // MARK: - Drawing

    /// One stat's fixed column: a label, then a value right-aligned in a space
    /// wide enough for that stat's largest possible value.
    private struct Column {
        let stat: StatID
        let label: String
        let labelWidth: CGFloat
        let valueWidth: CGFloat
        var width: CGFloat { labelWidth + valueWidth }
    }

    private var columns: [Column] {
        stats.map { stat in
            let label = showLabels ? "\(stat.menuBarAbbreviation) " : ""
            return Column(
                stat: stat,
                label: label,
                labelWidth: width(of: label),
                valueWidth: width(of: stat.menuBarWidestValue)
            )
        }
    }

    /// Renders the row to an image.
    ///
    /// Drawn rather than laid out as SwiftUI text because `MenuBarExtra`
    /// discards `.frame` and `.monospacedDigit` on its label — measured: the
    /// status item stayed 233 pt for "12%" but 231 pt for "11%", so digits were
    /// not equal width and the pinned frame had no effect. Drawing gives each
    /// stat a fixed column, so the row is exactly one width forever and values
    /// cannot shuffle each other sideways.
    ///
    /// Returned as a template image so macOS tints it for a light or dark menu
    /// bar automatically.
    func image(readings: (StatID) -> String) -> NSImage {
        let separatorWidth = width(of: separator)
        let overflowText = overflow > 0 ? "\(separator)+\(overflow)" : ""

        let totalWidth = columns.reduce(0) { $0 + $1.width }
            + separatorWidth * CGFloat(max(0, columns.count - 1))
            + width(of: overflowText)

        // Menu bar content is ~18 pt tall; this leaves room for descenders.
        let height = ceil(fontSize * 1.5)
        let size = NSSize(width: max(totalWidth, 1), height: height)

        let image = NSImage(size: size)
        image.lockFocus()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor.black // template: only alpha matters
        ]
        let baseline = (height - font.ascender + font.descender) / 2

        var x: CGFloat = 0
        for column in columns {
            (column.label as NSString).draw(
                at: NSPoint(x: x, y: baseline), withAttributes: attributes
            )

            // Right-align the value inside its column so digits stay put as the
            // number grows.
            let value = readings(column.stat) as NSString
            let valueX = x + column.labelWidth + column.valueWidth
                - ceil(value.size(withAttributes: attributes).width)
            value.draw(at: NSPoint(x: valueX, y: baseline), withAttributes: attributes)

            x += column.width + separatorWidth
        }

        if !overflowText.isEmpty {
            (overflowText as NSString).draw(
                at: NSPoint(x: x - separatorWidth, y: baseline), withAttributes: attributes
            )
        }

        image.unlockFocus()
        image.isTemplate = true
        return image
    }
}
