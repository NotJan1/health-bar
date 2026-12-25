import SwiftUI
import HealthBarCore

/// The window shown when the menu bar item is clicked: every stat, selected or
/// not, with a live value (R3); a toggle for menu bar visibility (R4); and
/// drag-to-reorder over the whole list (R5).
struct ExpandedView: View {
    @ObservedObject var feed: ReadingFeed
    @ObservedObject var preferences: Preferences

    var body: some View {
        VStack(spacing: 0) {
            header

            Divider()

            List {
                ForEach(preferences.order, id: \.self) { stat in
                    StatRow(
                        stat: stat,
                        reading: feed.reading(for: stat),
                        isVisible: preferences.isVisible(stat),
                        toggle: { preferences.toggle(stat) }
                    )
                }
                .onMove { source, destination in
                    preferences.move(fromOffsets: source, toOffset: destination)
                }
            }
            .listStyle(.inset)
            .environment(\.defaultMinListRowHeight, 28)

            Divider()

            footer
        }
        .frame(width: 380, height: 470)
    }

    private var header: some View {
        HStack {
            Image(systemName: "gauge.with.dots.needle.33percent")
                .foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("Health Bar")
                .font(.headline)
            Spacer()
            Text("\(preferences.menuBarStats.count) in menu bar")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var footer: some View {
        HStack {
            Text("Drag to reorder · click the eye to show in menu bar")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Spacer()

            Button {
                SettingsWindow.shared.show()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            // Also handled by the main menu, which covers the case where the
            // panel is closed but the app is active.
            .keyboardShortcut(",", modifiers: .command)
            .help("Settings (⌘,)")
            .accessibilityLabel("Settings")

            Menu {
                Button("Settings…") { SettingsWindow.shared.show() }
                Button("Reset Stat Layout") { preferences.resetToDefaults() }
                Divider()
                Button("Quit Health Bar") { NSApplication.shared.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .accessibilityLabel("More")
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

private struct StatRow: View {
    let stat: StatID
    let reading: StatReading
    let isVisible: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: toggle) {
                Image(systemName: isVisible ? "eye.fill" : "eye.slash")
                    .foregroundStyle(isVisible ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary))
                    .frame(width: 16)
            }
            .buttonStyle(.plain)
            .help(isVisible ? "Hide from menu bar" : "Show in menu bar")
            // Named per stat: a list of identical "eye" buttons gives no clue
            // which row each one belongs to.
            .accessibilityLabel("Show \(stat.title) in menu bar")
            .accessibilityValue(isVisible ? "On" : "Off")

            Image(systemName: stat.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 18)
                .accessibilityHidden(true)

            Text(stat.title)
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(reading.detailText)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(reading.isAvailable ? .primary : .secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .contentShape(Rectangle())
    }
}
