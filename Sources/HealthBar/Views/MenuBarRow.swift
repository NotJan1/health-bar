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
    /// Character drawn between stats; empty means the gap alone separates them.
    let separatorGlyph: String
    /// Points of gap either side of the separator.
    let spacing: CGFloat
    let fontSize: Double

    /// Beyond this the row crowds other menu bar items, so the remainder
    /// collapses into a "+N" marker.
    init(
        stats: [StatID], limit: Int, showLabels: Bool,
        separatorGlyph: String, spacing: CGFloat, fontSize: Double
    ) {
        let shown = Array(stats.prefix(limit))
        self.stats = shown
        self.overflow = stats.count - shown.count
        self.showLabels = showLabels
        self.separatorGlyph = separatorGlyph
        self.spacing = spacing
        self.fontSize = fontSize
    }

    /// Total gap between two stats: the requested spacing, plus room for the
    /// separator glyph when one is set.
    var gutter: CGFloat { spacing + width(of: separatorGlyph) }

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
        let printable = separatorGlyph.isEmpty ? "  " : " \(separatorGlyph) "
        return parts.joined(separator: printable)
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

    /// The row as a screen reader should say it. The row is a picture, so
    /// without this VoiceOver has nothing to read. Full names, because "PRS"
    /// and "▲C" mean nothing spoken.
    func spoken(_ value: (StatID) -> String) -> String {
        var parts = stats.map { "\($0.title) \(value($0))" }
        if overflow > 0 { parts.append("and \(overflow) more") }
        return "Health Bar: " + parts.joined(separator: ", ")
    }

    // MARK: - Drawing

    /// One stat's fixed column: a label, then a value in a space wide enough
    /// for that stat's largest possible value.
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

    /// Height of the drawn row.
    ///
    /// Grows with the font, since a fixed 18 pt cut the top and bottom off
    /// text at the larger sizes Settings offers. Never taller than the menu
    /// bar's own thickness (22 pt): AppKit scales an oversized status item
    /// image down to fit, which renders the text smaller than the font asks for.
    /// The largest size offered, 18 pt, needs 21.2 pt.
    var contentHeight: CGFloat {
        let lineHeight = ceil(font.ascender - font.descender)
        return min(max(18, lineHeight), NSStatusBar.system.thickness)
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
        let gutterWidth = gutter
        let overflowText = overflow > 0 ? "+\(overflow)" : ""

        // Values are resolved up front because the drawing handler below
        // escapes, and `readings` does not.
        let drawn = columns.map { (column: $0, value: readings($0.stat)) }

        let gutters = CGFloat(max(0, columns.count - 1)) + (overflowText.isEmpty ? 0 : 1)
        let totalWidth = columns.reduce(0) { $0 + $1.width }
            + gutterWidth * gutters
            + width(of: overflowText)

        let height = contentHeight
        let size = NSSize(width: max(totalWidth, 1), height: height)
        let font = self.font

        // drawingHandler re-renders at the display's backing scale. lockFocus
        // could bake a 1x bitmap that Retina then stretched, which read as thin
        // and washed out.
        let image = NSImage(size: size, flipped: false) { _ in
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black // template: only alpha matters
            ]
            let baseline = (height - font.ascender + font.descender) / 2

            var x: CGFloat = 0
            for item in drawn {
                (item.column.label as NSString).draw(
                    at: NSPoint(x: x, y: baseline), withAttributes: attributes
                )
                // The value sits tight against its label, with the column's
                // spare width trailing behind it. Right-aligning instead put
                // that slack between the label and the number, which made the
                // row look gappy and disconnected.
                (item.value as NSString).draw(
                    at: NSPoint(x: x + item.column.labelWidth, y: baseline),
                    withAttributes: attributes
                )
                x += item.column.width

                // Draw the separator centred in the gutter that follows, except
                // after the final column. Previously the gutter was advanced
                // past but nothing was drawn into it, so every separator style
                // looked identical.
                let isLast = item.column.stat == drawn.last?.column.stat
                if !isLast || !overflowText.isEmpty {
                    if !separatorGlyph.isEmpty {
                        let glyph = separatorGlyph as NSString
                        let glyphWidth = glyph.size(withAttributes: attributes).width
                        glyph.draw(
                            at: NSPoint(x: x + (gutterWidth - glyphWidth) / 2, y: baseline),
                            withAttributes: attributes
                        )
                    }
                    x += gutterWidth
                }
            }

            if !overflowText.isEmpty {
                (overflowText as NSString).draw(
                    at: NSPoint(x: x, y: baseline), withAttributes: attributes
                )
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = spoken { stat in
            drawn.first { $0.column.stat == stat }?.value ?? ""
        }
        return image
    }
}
