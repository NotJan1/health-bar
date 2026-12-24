import Foundation
import Testing
@testable import HealthBarCore

@Suite struct RateMeterTests {
    private let start = Date(timeIntervalSince1970: 1_000)

    private func counters(_ received: UInt64, _ sent: UInt64) -> RateMeter.Counters {
        .init(received: received, sent: sent)
    }

    @Test func needsTwoSamples() {
        var meter = RateMeter()
        #expect(meter.update(["en0": counters(100, 50)], at: start) == .measuring)
        #expect(meter.update(["en0": counters(300, 150)], at: start + 2)
            == .rate(.init(received: 100, sent: 50)))
    }

    /// The old 32-bit counters wrapped here and the rate read zero.
    @Test func crossesFourGigabytes() {
        var meter = RateMeter()
        let edge = UInt64(UInt32.max)
        _ = meter.update(["en0": counters(edge - 100, 0)], at: start)
        #expect(meter.update(["en0": counters(edge + 100, 0)], at: start + 1)
            == .rate(.init(received: 200, sent: 0)))
    }

    @Test func resetOnOneSourceKeepsTheOthers() {
        var meter = RateMeter()
        _ = meter.update(["en0": counters(1_000, 0), "en1": counters(9_000, 0)], at: start)
        #expect(meter.update(["en0": counters(1_500, 0), "en1": counters(0, 0)], at: start + 1)
            == .rate(.init(received: 500, sent: 0)))
    }

    /// A disk plugged in with a large lifetime total is not a burst of traffic.
    @Test func newSourceOnlySetsABaseline() {
        var meter = RateMeter()
        _ = meter.update(["en0": counters(0, 0)], at: start)
        #expect(meter.update(["en0": counters(0, 0), "en5": counters(1_000_000, 0)], at: start + 1)
            == .rate(.init(received: 0, sent: 0)))
    }

    @Test func pairedReadsShareOneInterval() {
        var meter = RateMeter()
        _ = meter.update(["en0": counters(0, 0)], at: start)
        let first = meter.update(["en0": counters(100, 100)], at: start + 1)
        #expect(meter.update(["en0": counters(5_000, 5_000)], at: start + 1.01) == first)
    }

    @Test func staleBaselineStartsOver() {
        var meter = RateMeter()
        _ = meter.update(["en0": counters(0, 0)], at: start)
        #expect(meter.update(["en0": counters(9_000, 0)], at: start + 3_600) == .measuring)
    }

    @Test func failureIsNotZero() {
        var meter = RateMeter()
        #expect(meter.update(nil, at: start) == .failed)
    }
}
