import Foundation
import Testing
@testable import HealthBarCore

private final class FakeProvider: StatProvider {
    let stats: [StatID] = [.cpuUsage, .diskFree]
    private let lock = NSLock()
    private var counts: [StatID: Int] = [:]
    var first: StatReading?

    func read(_ id: StatID) -> StatReading {
        lock.lock(); defer { lock.unlock() }
        counts[id, default: 0] += 1
        if let first, counts[id] == 1 { return first }
        return StatReading(compact: "\(id.rawValue)")
    }

    func count(_ id: StatID) -> Int {
        lock.lock(); defer { lock.unlock() }
        return counts[id] ?? 0
    }
}

@MainActor
@Suite struct StatsEngineTests {
    /// Waits for the background poll rather than a fixed time, so a slow
    /// machine doesn't fail the test.
    private func eventually(within seconds: Double = 4, _ condition: () -> Bool) async throws -> Bool {
        let deadline = Date() + seconds
        while !condition() {
            if Date() > deadline { return false }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        return true
    }

    @Test func pollsHiddenStatsOnlyWhileThePanelIsOpen() async throws {
        let provider = FakeProvider()
        let engine = StatsEngine(providers: [provider])
        engine.menuBarStats = [.cpuUsage]
        engine.start()
        defer { engine.stop() }

        #expect(try await eventually { engine.menuBarFeed.reading(for: .cpuUsage).compact == "cpuUsage" })
        #expect(provider.count(.diskFree) == 0)
        #expect(engine.panelFeed.readings.isEmpty)

        engine.isPanelOpen = true
        #expect(try await eventually { engine.panelFeed.reading(for: .diskFree).compact == "diskFree" })
        #expect(engine.panelFeed.reading(for: .cpuUsage).compact == "cpuUsage")
    }

    @Test func aStatAddedToTheMenuBarIsReadAtOnce() async throws {
        let provider = FakeProvider()
        let engine = StatsEngine(providers: [provider])
        engine.menuBarStats = [.cpuUsage]
        engine.start()
        defer { engine.stop() }

        engine.menuBarStats = [.cpuUsage, .diskFree]
        #expect(try await eventually { engine.menuBarFeed.reading(for: .diskFree).compact == "diskFree" })
    }

    /// Disk Free is on a 5 s interval, so only the early retry can clear this
    /// within the 4 s allowed.
    @Test func measuringIsRetriedOnTheNextTick() async throws {
        let provider = FakeProvider()
        provider.first = .measuring
        let engine = StatsEngine(providers: [provider])
        engine.menuBarStats = [.diskFree]
        engine.start()
        defer { engine.stop() }

        #expect(try await eventually { engine.menuBarFeed.reading(for: .diskFree).compact == "diskFree" })
    }
}
