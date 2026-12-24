import Foundation
import Testing
@testable import HealthBarCore

@Suite struct ProcessSamplerTests {
    /// The first sample used to name an arbitrary process at 0%.
    @Test func cpuNeedsTwoSamplesButMemoryDoesNot() throws {
        let sampler = ProcessSampler()
        let first = try #require(sampler.sample())
        #expect(first.byCPU == nil)
        #expect(first.byMemory.first != nil)

        Thread.sleep(forTimeInterval: 1)
        let second = try #require(sampler.sample())
        #expect(second.byCPU?.first != nil)
    }
}
