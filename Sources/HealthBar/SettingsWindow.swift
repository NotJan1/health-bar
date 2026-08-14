import AppKit
import SwiftUI
import HealthBarCore

/// Hosts the Settings window.
///
/// SwiftUI's `Settings` scene is awkward for a menu bar accessory — the app has
/// no menu bar of its own to hang ⌘, off, and the window can open behind other
/// apps. Owning an `NSWindow` directly keeps the behaviour predictable.
@MainActor
final class SettingsWindow {
    static let shared = SettingsWindow()

    private var window: NSWindow?

    func show() {
        if let window {
            bringToFront(window)
            return
        }

        let state = AppState.shared
        let view = SettingsView(settings: state.settings, preferences: state.preferences, power: state.power)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 340),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Health Bar Settings"
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        window.center()

        self.window = window
        bringToFront(window)
    }

    private func bringToFront(_ window: NSWindow) {
        // An accessory app isn't activated by default, so the window would open
        // behind whatever the user was using.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
