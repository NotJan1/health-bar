import Foundation
import IOKit.ps
import Combine

/// Tracks whether the Mac is on the power adapter and whether Low Power Mode is
/// on, so the refresh rate can follow them.
///
/// Both are event-driven rather than polled — there is a notification for each,
/// and a monitor that woke up constantly to check whether it should slow down
/// would rather defeat the point.
@MainActor
public final class PowerStateMonitor: ObservableObject {
    @Published public private(set) var isOnACPower: Bool
    @Published public private(set) var isLowPowerMode: Bool

    private var runLoopSource: CFRunLoopSource?

    public init() {
        isOnACPower = Self.readIsOnAC()
        isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(powerStateChanged),
            name: .NSProcessInfoPowerStateDidChange,
            object: nil
        )

        startPowerSourceNotifications()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        }
    }

    @objc private func powerStateChanged() {
        Task { @MainActor in
            isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    private func startPowerSourceNotifications() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let monitor = Unmanaged<PowerStateMonitor>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in monitor.refreshACState() }
        }

        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else {
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        runLoopSource = source
    }

    private func refreshACState() {
        let value = Self.readIsOnAC()
        if value != isOnACPower { isOnACPower = value }
    }

    private static func readIsOnAC() -> Bool {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else {
            return true
        }

        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(snapshot, source)?
                .takeUnretainedValue() as? [String: Any],
                  let state = description[kIOPSPowerSourceStateKey] as? String else { continue }
            return state == kIOPSACPowerValue
        }

        // No battery at all — a desktop is always on mains.
        return true
    }
}
