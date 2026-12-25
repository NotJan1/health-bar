import Foundation
import Testing
@testable import HealthBarCore

@MainActor
@Suite struct AppSettingsTests {
    /// Low Power Mode outranks the on-adapter rule when both apply.
    @Test func automaticRefreshRules() throws {
        let suite = "healthbar.tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = AppSettings(defaults: defaults)
        settings.autoFastOnPower = true
        settings.autoSaverInLowPower = true

        #expect(settings.effectiveRefreshRate(isOnAC: false, isLowPowerMode: false) == .normal)
        #expect(settings.effectiveRefreshRate(isOnAC: true, isLowPowerMode: false) == .fast)
        #expect(settings.effectiveRefreshRate(isOnAC: false, isLowPowerMode: true) == .saver)
        #expect(settings.effectiveRefreshRate(isOnAC: true, isLowPowerMode: true) == .saver)
    }
}
