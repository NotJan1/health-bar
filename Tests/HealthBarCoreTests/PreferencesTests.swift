import Foundation
import Testing
@testable import HealthBarCore

@MainActor
@Suite final class PreferencesTests {
    private let suite = "healthbar.tests.\(UUID().uuidString)"
    private let defaults: UserDefaults
    private let all: [StatID] = [.cpuUsage, .cpuTemperature, .memoryUsed, .diskFree]
    private var withoutTemperature: [StatID] { all.filter { $0 != .cpuTemperature } }

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }
    deinit { UserDefaults.standard.removePersistentDomain(forName: suite) }

    private func load(_ available: [StatID]) -> Preferences {
        Preferences(defaults: defaults, availableStats: available)
    }

    @Test func firstRunShowsCPUAndMemory() {
        let preferences = load(all)
        #expect(preferences.order == all)
        #expect(preferences.menuBarStats == [.cpuUsage, .memoryUsed])
    }

    /// One launch where the sensor didn't answer used to send it to the end of
    /// the list and out of the menu bar.
    @Test func unavailableStatKeepsItsPlaceAndVisibility() {
        load(all).setVisible(.cpuTemperature, true)

        let degraded = load(withoutTemperature)
        #expect(degraded.order == withoutTemperature)
        #expect(!degraded.menuBarStats.contains(.cpuTemperature))
        degraded.toggle(.diskFree) // forces a save

        let recovered = load(all)
        #expect(recovered.order == all)
        #expect(recovered.menuBarStats == all)
    }

    @Test func reorderingAroundAnUnavailableStat() {
        _ = load(all)
        let degraded = load(withoutTemperature)
        degraded.move(fromOffsets: [2], toOffset: 0)
        #expect(degraded.order == [.diskFree, .cpuUsage, .memoryUsed])
        #expect(load(all).order == [.diskFree, .cpuTemperature, .cpuUsage, .memoryUsed])
    }

    /// SwiftUI's contract: the destination indexes the list before removal.
    @Test func moveMatchesSwiftUI() {
        let preferences = load(all)
        preferences.move(fromOffsets: [0], toOffset: 3)
        #expect(preferences.order == [.cpuTemperature, .memoryUsed, .cpuUsage, .diskFree])
        preferences.move(fromOffsets: [3], toOffset: 0)
        #expect(preferences.order == [.diskFree, .cpuTemperature, .memoryUsed, .cpuUsage])
    }

    @Test func newStatIsAppended() {
        defaults.set(["memoryUsed", "cpuUsage"], forKey: "statOrder")
        #expect(load([.cpuUsage, .memoryUsed, .diskFree]).order == [.memoryUsed, .cpuUsage, .diskFree])
    }
}
