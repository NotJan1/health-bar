import AppKit
import Foundation
import SwiftUI
import HealthBarCore

/// Headless self-check, enabled with `HEALTHBAR_DIAG=1`.
///
/// The menu bar is not scriptable without Screen Recording or Accessibility
/// permission, so this reports from inside the process instead: whether the
/// status item actually exists, and what every stat currently reads. Used to
/// verify the app end-to-end without a human watching the menu bar.
@MainActor
enum Diagnostics {
    static func runIfRequested() {
        // HEALTHBAR_DIAG_LOGIN=off unregisters the login item. Only ever used
        // to undo a registration, never to create one.
        if ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_LOGIN"] == "off" {
            let error = LaunchAtLogin.set(false)
            emit("unregister -> \(error ?? "ok"); status now \(LaunchAtLogin.statusDescription)")
        }

        guard ProcessInfo.processInfo.environment["HEALTHBAR_DIAG"] != nil else { return }
        let cycles = Int(ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_CYCLES"] ?? "3") ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            Task { @MainActor in await report(cycles: cycles) }
        }
    }

    private static func emit(_ text: String) {
        FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
    }

    /// Width of the menu bar item, which changes when the row's contents
    /// change — the observable proof that a toggle reached the menu bar (R4).
    private static var statusItemWidth: Int? {
        NSApp.windows
            .first { String(describing: type(of: $0)).contains("StatusBar") }
            .map { Int($0.frame.width) }
    }

    /// Writes what the menu bar item actually renders to a PNG.
    ///
    /// The menu bar can't be screenshotted without Screen Recording permission,
    /// so this captures the status item's own view from inside the process.
    @discardableResult
    private static func captureStatusItem(to path: String) -> Bool {
        guard let window = NSApp.windows.first(where: {
            String(describing: type(of: $0)).contains("StatusBar")
        }), let view = window.contentView else { return false }

        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }

        try? data.write(to: URL(fileURLWithPath: path))
        emit("captured status item -> \(path) (\(Int(view.bounds.width))x\(Int(view.bounds.height)))")
        return true
    }

    /// Renders the expanded view offscreen and writes it to a PNG, so the panel
    /// that appears on click (R3) can be checked without opening the menu.
    private static func captureExpandedView(to path: String) {
        let state = AppState.shared
        capture(
            ExpandedView(feed: state.engine.panelFeed, preferences: state.preferences),
            size: NSSize(width: 380, height: 470),
            to: path
        )
    }

    /// Renders Settings against a throwaway UserDefaults suite.
    ///
    /// SwiftUI writes a control's resolved value back through its binding
    /// during layout, so rendering this view against the live settings object
    /// silently rewrote real preferences. Everything here is isolated: the
    /// scratch domain is deleted afterwards, and `isCapture` neuters the
    /// login-item toggle, which is system state no suite can contain.
    private static func captureSettings(to path: String) {
        let suiteName = "com.healthbar.capture-scratch"
        guard let scratch = UserDefaults(suiteName: suiteName) else { return }
        defer { UserDefaults.standard.removePersistentDomain(forName: suiteName) }

        // Seed the scratch copy from the real settings so the capture reflects
        // what the user would actually see.
        let real = AppState.shared.settings
        scratch.set(real.appearance.rawValue, forKey: "appearance")
        scratch.set(real.refreshRate.rawValue, forKey: "refreshRate")
        scratch.set(real.temperatureUnit.rawValue, forKey: "temperatureUnit")
        scratch.set(real.networkUnit.rawValue, forKey: "networkUnit")
        scratch.set(real.separator.rawValue, forKey: "separator")
        scratch.set(real.menuBarFontSize, forKey: "menuBarFontSize")
        scratch.set(real.maxMenuBarStats, forKey: "maxMenuBarStats")
        scratch.set(real.showStatLabels, forKey: "showStatLabels")
        scratch.set(real.autoFastOnPower, forKey: "autoFastOnPower")
        scratch.set(real.autoSaverInLowPower, forKey: "autoSaverInLowPower")

        let state = AppState.shared
        capture(
            SettingsView(
                settings: AppSettings(defaults: scratch),
                preferences: state.preferences,
                power: state.power,
                isCapture: true
            ),
            size: NSSize(width: 460, height: 340),
            to: path
        )
    }

    private static func capture<V: View>(_ view: V, size: NSSize, to path: String) {
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        // The real MenuBarExtra window supplies a material behind the content;
        // offscreen there is none, so paint one or the capture shows dark-mode
        // text on white.
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        // Give the hosting view a window so it picks up real material and
        // appearance rather than rendering unstyled.
        let window = NSWindow(
            contentRect: hosting.frame,
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.contentView = hosting
        window.layoutIfNeeded()

        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: URL(fileURLWithPath: path))
        emit("captured -> \(path)")
    }

    /// Exercises toggle + reorder so persistence can be checked by relaunching
    /// (R1, R4, R5). Enabled with `HEALTHBAR_DIAG_MUTATE=1`.
    private static func mutate() async {
        let state = AppState.shared
        emit("=== mutation check ===")
        emit("before: row=\(state.preferences.menuBarStats.map(\.rawValue).joined(separator: ",")) width=\(statusItemWidth.map(String.init) ?? "?")")
        let capturePath = ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_CAPTURE"]
        if let capturePath { captureStatusItem(to: capturePath + "-before.png") }

        // R4: make a hidden stat visible.
        state.preferences.setVisible(.cpuTemperature, true)
        // R5: drag it to the front of the full list.
        guard let index = state.preferences.order.firstIndex(of: .cpuTemperature) else { return }
        state.preferences.move(fromOffsets: IndexSet(integer: index), toOffset: 0)

        // Let SwiftUI redraw the menu bar item before measuring it.
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        emit("after:  row=\(state.preferences.menuBarStats.map(\.rawValue).joined(separator: ",")) width=\(statusItemWidth.map(String.init) ?? "?")")
        emit("order[0..3]: \(state.preferences.order.prefix(3).map(\.rawValue).joined(separator: ","))")
        if let capturePath { captureStatusItem(to: capturePath + "-after.png") }
        emit("=== done ===")
        NSApp.terminate(nil)
    }

    private static func report(cycles: Int) async {
        if ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_MUTATE"] != nil {
            await mutate()
            return
        }
        let state = AppState.shared

        emit("=== status item ===")
        emit("activation policy: \(NSApp.activationPolicy() == .accessory ? "accessory (no Dock icon)" : "other")")
        let statusWindows = NSApp.windows.filter { String(describing: type(of: $0)).contains("StatusBar") }
        if statusWindows.isEmpty {
            emit("!! no status bar window — menu bar item is NOT installed")
        } else {
            for window in statusWindows {
                emit("status item: visible=\(window.isVisible) width=\(Int(window.frame.width)) level=\(window.level.rawValue)")
            }
        }

        // The label sits on the image or the button depending on macOS version,
        // so report every one found.
        func labels(_ view: NSView) -> [String] {
            [view.accessibilityLabel(), (view as? NSButton)?.image?.accessibilityDescription]
                .compactMap { $0 }.filter { !$0.isEmpty } + view.subviews.flatMap(labels)
        }
        let spoken = Set(statusWindows.compactMap(\.contentView).flatMap(labels))
        emit("spoken label: \(spoken.isEmpty ? "!! none" : spoken.sorted().joined(separator: " | "))")

        // Width stability, checked with synthetic values rather than by
        // generating real load to make a number change digits.
        let state0 = AppState.shared
        let row = MenuBarRow(
            stats: state0.preferences.menuBarStats,
            limit: state0.settings.maxMenuBarStats,
            showLabels: state0.settings.showStatLabels,
            separatorGlyph: state0.settings.separator.glyph,
            spacing: state0.settings.menuBarStatSpacing,
            fontSize: state0.settings.menuBarFontSize
        )
        // The row is drawn, so the invariant that matters is the rendered image
        // width: it must not move as values change digits.
        emit("\n=== row width (drawn image) ===")
        var widths: Set<CGFloat> = []
        for probe in ["1%", "9%", "10%", "99%", "100%", "–", "8.3 Kbps"] {
            let image = row.image(readings: { _ in probe })
            widths.insert(image.size.width)
            emit(String(format: "  every value = %-9@ -> %.1f pt", probe, image.size.width))
        }
        emit(widths.count == 1
             ? "  ✓ constant across all probes"
             : "  !! width varies: \(widths.sorted())")

        emit("\n=== key equivalents ===")
        if let menu = NSApp.mainMenu {
            emit("  mainMenu has \(menu.items.count) top-level item(s): \(menu.items.map { $0.title.isEmpty ? "<untitled>" : $0.title }.joined(separator: ", "))")
            for item in menu.items {
                // Submenus are populated lazily; force it so the items exist.
                item.submenu?.update()
                emit("   submenu \"\(item.title)\": \(item.submenu?.items.count ?? 0) item(s)")
                for sub in item.submenu?.items ?? [] where !sub.keyEquivalent.isEmpty {
                    let modifiers = sub.keyEquivalentModifierMask.contains(.command) ? "⌘" : ""
                    emit("  \(modifiers)\(sub.keyEquivalent.uppercased())  \(sub.title)  target=\(sub.target != nil ? "set" : "nil")")
                }
            }
        } else {
            emit("  !! no main menu — key equivalents will not be delivered")
        }

        emit("\n=== settings ===")
        emit("appearance=\(state.settings.appearance.rawValue) refresh=\(state.settings.refreshRate.rawValue) temp=\(state.settings.temperatureUnit.rawValue) net=\(state.settings.networkUnit.rawValue)")
        emit("menuBar: labels=\(state.settings.showStatLabels) sep=\(state.settings.separator.rawValue) spacing=\(state.settings.menuBarStatSpacing) size=\(state.settings.menuBarFontSize) max=\(state.settings.maxMenuBarStats)")
        emit("power: onAC=\(state.power.isOnACPower) lowPowerMode=\(state.power.isLowPowerMode)")
        emit("refresh: chosen=\(state.settings.refreshRate.rawValue) effective=\(state.effectiveRefreshRate.rawValue) reason=\(state.refreshOverrideReason ?? "none") multiplier=\(RuntimeSettings.refreshMultiplier)")
        // Read-only: never registers a login item as a side effect of a check.
        emit("launchAtLogin: status=\(LaunchAtLogin.statusDescription)")

        if ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_SETTINGS"] != nil {
            SettingsWindow.shared.show()
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            let titled = NSApp.windows.filter { $0.title.contains("Settings") }
            for window in titled {
                emit("settings window: visible=\(window.isVisible) size=\(Int(window.frame.width))x\(Int(window.frame.height)) key=\(window.isKeyWindow)")
            }
            if titled.isEmpty { emit("!! settings window did not open") }
        }

        // The auto-switch rules are a pure function of (onAC, lowPowerMode), so
        // all four cases can be checked without plugging anything in or
        // changing the user's system settings.
        emit("auto-switch truth table (fast-on-AC=\(state.settings.autoFastOnPower), saver-in-LPM=\(state.settings.autoSaverInLowPower)):")
        for onAC in [false, true] {
            for lowPower in [false, true] {
                let rate = state.settings.effectiveRefreshRate(isOnAC: onAC, isLowPowerMode: lowPower)
                emit("  onAC=\(onAC ? "Y" : "N") lowPower=\(lowPower ? "Y" : "N") -> \(rate.rawValue)")
            }
        }

        emit("\n=== available stats: \(state.engine.availableStats.count) ===")
        emit("menu bar row: \(state.preferences.menuBarStats.map(\.rawValue).joined(separator: ", "))")

        // The real panel is closed, so poll everything as if it were open.
        state.engine.isPanelOpen = true

        for cycle in 1...cycles {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            emit("\n--- sample \(cycle) --- status item width: \(statusItemWidth.map(String.init) ?? "?")")
            for stat in state.preferences.order {
                let reading = state.engine.panelFeed.reading(for: stat)
                let marker = state.preferences.isVisible(stat) ? "*" : " "
                emit(String(
                    format: "%@ %-24@ %-14@ | %@",
                    marker, stat.rawValue, reading.compactText, reading.detailText
                ))
            }
        }

        if let capturePath = ProcessInfo.processInfo.environment["HEALTHBAR_DIAG_CAPTURE"] {
            captureStatusItem(to: capturePath + "-menubar.png")
            captureExpandedView(to: capturePath + "-expanded.png")
            captureSettings(to: capturePath + "-settings.png")
        }

        emit("\n=== done ===")
        NSApp.terminate(nil)
    }
}
