import SwiftUI
import AppKit
import HealthBarCore

@main
struct HealthBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @ObservedObject private var engine = AppState.shared.engine
    @ObservedObject private var preferences = AppState.shared.preferences
    @ObservedObject private var settings = AppState.shared.settings

    var body: some Scene {
        MenuBarExtra {
            ExpandedView(engine: engine, preferences: preferences)
        } label: {
            MenuBarLabel(engine: engine, preferences: preferences, settings: settings)
        }
        .menuBarExtraStyle(.window)
        .commands {
            // Replaces the standard Settings item so ⌘, behaves as it does in
            // every other Mac app. SwiftUI owns the main menu for this scene
            // and rebuilds it after launch, so installing an NSMenu by hand
            // from the app delegate just gets overwritten.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { SettingsWindow.shared.show() }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // No Dock icon, no app menu — this is a menu bar accessory. The bundle's
        // LSUIElement covers the same thing; this also applies when the binary
        // is launched directly.
        NSApp.setActivationPolicy(.accessory)

        MainActor.assumeIsolated {
            AppState.shared.start()
            Diagnostics.runIfRequested()
        }
    }
}
