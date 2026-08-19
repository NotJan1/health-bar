import AppKit
import Foundation
import Combine

// MARK: - Setting value types

public enum AppearanceMode: String, CaseIterable, Codable, Sendable {
    case system, light, dark

    public var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

public enum TemperatureUnit: String, CaseIterable, Codable, Sendable {
    case celsius, fahrenheit

    public var title: String {
        switch self {
        case .celsius: return "Celsius (°C)"
        case .fahrenheit: return "Fahrenheit (°F)"
        }
    }

    public var suffix: String {
        switch self {
        case .celsius: return "°C"
        case .fahrenheit: return "°F"
        }
    }

    public func convert(fromCelsius celsius: Double) -> Double {
        switch self {
        case .celsius: return celsius
        case .fahrenheit: return celsius * 9 / 5 + 32
        }
    }
}

public enum NetworkUnit: String, CaseIterable, Codable, Sendable {
    case bytes, bits

    public var title: String {
        switch self {
        case .bytes: return "Bytes (MB/s)"
        case .bits: return "Bits (Mbps)"
        }
    }
}

public enum RefreshRate: String, CaseIterable, Codable, Sendable {
    case fast, normal, saver

    public var title: String {
        switch self {
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .saver: return "Battery saver"
        }
    }

    public var detail: String {
        switch self {
        case .fast: return "Updates twice as often. Slightly higher power use."
        case .normal: return "The default balance of responsiveness and power use."
        case .saver: return "Updates half as often. Easiest on the battery."
        }
    }

    /// Multiplier applied to each stat's base refresh interval.
    public var multiplier: Double {
        switch self {
        case .fast: return 0.5
        case .normal: return 1.0
        case .saver: return 2.0
        }
    }
}

public enum SeparatorStyle: String, CaseIterable, Codable, Sendable {
    case space, bullet, pipe, slash

    public var title: String {
        switch self {
        case .space: return "None"
        case .bullet: return "Bullet ·"
        case .pipe: return "Pipe |"
        case .slash: return "Slash /"
        }
    }

    /// The character drawn between stats. Empty means the gap alone separates
    /// them; the gap itself is set by `menuBarStatSpacing`.
    public var glyph: String {
        switch self {
        case .space: return ""
        case .bullet: return "·"
        case .pipe: return "|"
        case .slash: return "/"
        }
    }
}

// MARK: - Thread-safe snapshot

/// Settings that the stat providers need while running on the polling queue.
///
/// `AppSettings` is main-actor bound because it drives SwiftUI, but providers
/// read on a background queue, so the few values they care about are mirrored
/// here behind a lock.
public enum RuntimeSettings {
    private static let lock = NSLock()

    private static var _temperatureUnit: TemperatureUnit = .celsius
    private static var _networkUnit: NetworkUnit = .bytes
    private static var _refreshMultiplier: Double = 1.0

    public static var temperatureUnit: TemperatureUnit {
        get { lock.lock(); defer { lock.unlock() }; return _temperatureUnit }
        set { lock.lock(); _temperatureUnit = newValue; lock.unlock() }
    }

    public static var networkUnit: NetworkUnit {
        get { lock.lock(); defer { lock.unlock() }; return _networkUnit }
        set { lock.lock(); _networkUnit = newValue; lock.unlock() }
    }

    public static var refreshMultiplier: Double {
        get { lock.lock(); defer { lock.unlock() }; return _refreshMultiplier }
        set { lock.lock(); _refreshMultiplier = newValue; lock.unlock() }
    }
}

// MARK: - Settings

/// App-wide preferences, distinct from `Preferences`, which owns only which
/// stats appear in the menu bar and in what order.
@MainActor
public final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        appearance = Self.load(defaults, "appearance", default: AppearanceMode.system)
        temperatureUnit = Self.load(defaults, "temperatureUnit", default: TemperatureUnit.celsius)
        networkUnit = Self.load(defaults, "networkUnit", default: NetworkUnit.bytes)
        refreshRate = Self.load(defaults, "refreshRate", default: RefreshRate.normal)
        separator = Self.load(defaults, "separator", default: SeparatorStyle.space)

        menuBarFontSize = defaults.object(forKey: "menuBarFontSize") as? Double ?? Self.systemMenuBarFontSize
        maxMenuBarStats = defaults.object(forKey: "maxMenuBarStats") as? Int ?? 5
        menuBarStatSpacing = defaults.object(forKey: "menuBarStatSpacing") as? Double ?? 10
        showStatLabels = defaults.object(forKey: "showStatLabels") as? Bool ?? true
        autoFastOnPower = defaults.object(forKey: "autoFastOnPower") as? Bool ?? false
        autoSaverInLowPower = defaults.object(forKey: "autoSaverInLowPower") as? Bool ?? true

        syncRuntime()
    }

    // MARK: Stored settings

    @Published public var appearance: AppearanceMode {
        didSet { save(appearance, "appearance") }
    }

    @Published public var temperatureUnit: TemperatureUnit {
        didSet { save(temperatureUnit, "temperatureUnit"); syncRuntime() }
    }

    @Published public var networkUnit: NetworkUnit {
        didSet { save(networkUnit, "networkUnit"); syncRuntime() }
    }

    @Published public var refreshRate: RefreshRate {
        didSet { save(refreshRate, "refreshRate") }
    }

    /// Speed up automatically while on the power adapter.
    @Published public var autoFastOnPower: Bool {
        didSet { defaults.set(autoFastOnPower, forKey: "autoFastOnPower") }
    }

    /// Slow down automatically while macOS Low Power Mode is on.
    @Published public var autoSaverInLowPower: Bool {
        didSet { defaults.set(autoSaverInLowPower, forKey: "autoSaverInLowPower") }
    }

    /// The rate actually in force once the automatic rules are applied.
    ///
    /// Low Power Mode wins over the on-adapter rule: both can be true at once
    /// on a laptop charging in Low Power Mode, and an explicit request to
    /// conserve power outranks "it's plugged in".
    public func effectiveRefreshRate(isOnAC: Bool, isLowPowerMode: Bool) -> RefreshRate {
        if autoSaverInLowPower, isLowPowerMode { return .saver }
        if autoFastOnPower, isOnAC { return .fast }
        return refreshRate
    }

    /// Why the effective rate differs from the chosen one, for the UI to show.
    public func refreshOverrideReason(isOnAC: Bool, isLowPowerMode: Bool) -> String? {
        if autoSaverInLowPower, isLowPowerMode { return "Low Power Mode is on" }
        if autoFastOnPower, isOnAC { return "on the power adapter" }
        return nil
    }

    @Published public var separator: SeparatorStyle {
        didSet { save(separator, "separator") }
    }

    /// The size macOS uses for its own menu bar text, so Health Bar matches
    /// its neighbours by default instead of looking undersized beside them.
    public static var systemMenuBarFontSize: Double {
        Double(NSFont.menuBarFont(ofSize: 0).pointSize)
    }

    /// Point size of the menu bar text.
    @Published public var menuBarFontSize: Double {
        didSet { defaults.set(menuBarFontSize, forKey: "menuBarFontSize") }
    }

    /// Points of gap between one stat and the next, either side of the
    /// separator glyph when there is one.
    @Published public var menuBarStatSpacing: Double {
        didSet { defaults.set(menuBarStatSpacing, forKey: "menuBarStatSpacing") }
    }

    /// How many stats render before the row collapses into a "+N" marker.
    @Published public var maxMenuBarStats: Int {
        didSet { defaults.set(maxMenuBarStats, forKey: "maxMenuBarStats") }
    }

    /// Whether the menu bar shows "CPU 20%" or just "20%".
    @Published public var showStatLabels: Bool {
        didSet { defaults.set(showStatLabels, forKey: "showStatLabels") }
    }

    // MARK: Launch at login

    /// Not stored here — the system owns this state, so it is read from and
    /// written to `SMAppService` directly (see `LaunchAtLogin`).
    @Published public var launchAtLoginError: String?

    // MARK: Helpers

    private func save<T: RawRepresentable>(_ value: T, _ key: String) where T.RawValue == String {
        defaults.set(value.rawValue, forKey: key)
    }

    private static func load<T: RawRepresentable>(
        _ defaults: UserDefaults, _ key: String, default fallback: T
    ) -> T where T.RawValue == String {
        guard let raw = defaults.string(forKey: key), let value = T(rawValue: raw) else {
            return fallback
        }
        return value
    }

    /// The refresh multiplier is owned by `AppState`, which knows the power
    /// state the automatic rules depend on.
    private func syncRuntime() {
        RuntimeSettings.temperatureUnit = temperatureUnit
        RuntimeSettings.networkUnit = networkUnit
    }

    public func resetToDefaults() {
        appearance = .system
        temperatureUnit = .celsius
        networkUnit = .bytes
        refreshRate = .normal
        separator = .space
        menuBarFontSize = Self.systemMenuBarFontSize
        maxMenuBarStats = 5
        menuBarStatSpacing = 10
        showStatLabels = true
        autoFastOnPower = false
        autoSaverInLowPower = true
    }

    public var versionString: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "Version \(version) (\(build))"
    }
}
