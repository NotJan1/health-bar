import Foundation
import Testing
@testable import HealthBarCore

@Suite struct SystemInfoTests {
    /// Wall-clock time since boot includes sleep, so it can never be less than
    /// the awake-only uptime.
    @Test func bootTimeIncludesSleep() throws {
        let booted = try #require(SystemInfo.bootTime)
        let sinceBoot = Date().timeIntervalSince(booted)
        #expect(sinceBoot >= ProcessInfo.processInfo.systemUptime - 5)
    }
}
