import SwiftUI
import AppKit
import HealthBarCore

@main
struct HealthBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    // Not observed here: each view observes the feed it shows, so a new menu
    // bar reading doesn't re-evaluate the scene and the panel with it.
    private let state = AppState.shared

    var body: some Scene {
        MenuBarExtra {
            ExpandedView(feed: state.engine.panelFeed, preferences: state.preferences)
                .background(WindowVisibilityReader { state.engine.isPanelOpen = $0 })
        } label: {
            MenuBarLabel(
                feed: state.engine.menuBarFeed,
                preferences: state.preferences,
                settings: state.settings
            )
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
