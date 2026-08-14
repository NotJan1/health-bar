import Foundation
import ServiceManagement

/// Start-on-boot, backed by `SMAppService`.
///
/// The system owns this state, not UserDefaults — the user can also turn it off
/// in System Settings › General › Login Items, so it is always read back from
/// the service rather than cached.
public enum LaunchAtLogin {
    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    /// True when the app is registered but the user disabled it in System
    /// Settings, which the app cannot override.
    public static var requiresApproval: Bool {
        SMAppService.mainApp.status == .requiresApproval
    }

    public static var statusDescription: String {
        switch SMAppService.mainApp.status {
        case .notRegistered: return "notRegistered"
        case .enabled: return "enabled"
        case .requiresApproval: return "requiresApproval"
        case .notFound: return "notFound"
        @unknown default: return "unknown(\(SMAppService.mainApp.status.rawValue))"
        }
    }

    /// Returns nil on success, or a message describing why it failed.
    @discardableResult
    public static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                // Registering an app that is already registered throws, so make
                // this idempotent.
                guard SMAppService.mainApp.status != .enabled else { return nil }
                try SMAppService.mainApp.register()
            } else {
                guard SMAppService.mainApp.status == .enabled else { return nil }
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            Log.warning("launch at login \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
            return Self.explain(error)
        }
    }

    private static func explain(_ error: Error) -> String {
        // Login-item registration records the app's current location. Moving
        // the bundle afterwards invalidates it, which is the common failure for
        // an app run out of a build directory.
        let message = error.localizedDescription
        if (error as NSError).code == 1 {
            return "Couldn't register. Move Health Bar.app to /Applications and try again."
        }
        return message
    }
}
