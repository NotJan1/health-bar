import Foundation
import Testing
@testable import HealthBarCore

@Suite struct CPUProviderTests {
    /// The core split used to refresh only when total CPU usage was also read.
    @Test func coreSplitRefreshesOnItsOwn() throws {
        let provider = CPUProvider()
        guard provider.isAvailable(.cpuEfficiencyCores) else { return }
        var seen: Set<String> = []
        for _ in 0..<8 {
            Thread.sleep(forTimeInterval: 0.3)
            seen.insert(provider.read(.cpuEfficiencyCores).detailText)
        }
        #expect(seen.count > 1)
    }
}
