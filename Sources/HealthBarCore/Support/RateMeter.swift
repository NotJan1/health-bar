import Foundation

/// Turns cumulative byte counters into a rate.
///
/// Counters are compared per source (network interface, disk) rather than as
/// one sum, so a source that resets or disappears cannot cancel out traffic on
/// the others.
struct RateMeter {
    struct Counters: Equatable {
        var received: UInt64
        var sent: UInt64
    }

    struct Rate: Equatable {
        /// Bytes per second.
        var received: Double
        var sent: Double
    }

    enum Result: Equatable {
        /// The counters could not be read.
        case failed
        /// There is only a baseline so far; the next sample gives a rate.
        case measuring
        case rate(Rate)
    }

    /// Paired stats (read/write, up/down) are read back to back. Within this
    /// window they share one result, so both describe the same interval.
    static let minimumInterval: TimeInterval = 0.25

    /// Past this the baseline predates a sleep or a stretch when nobody was
    /// looking, and the average over it would not describe the present.
    static let maximumInterval: TimeInterval = 15

    private var baseline: (counters: [String: Counters], time: Date)?
    private var latest: Rate?

    mutating func update(_ counters: [String: Counters]?, at now: Date = Date()) -> Result {
        guard let counters else { return .failed }

        guard let previous = baseline else { return restart(counters, now) }
        let elapsed = now.timeIntervalSince(previous.time)
        guard elapsed >= 0, elapsed <= Self.maximumInterval else { return restart(counters, now) }
        guard elapsed >= Self.minimumInterval else { return latest.map(Result.rate) ?? .measuring }

        var received = 0.0
        var sent = 0.0
        for (source, current) in counters {
            guard let old = previous.counters[source] else { continue }
            if current.received > old.received { received += Double(current.received - old.received) }
            if current.sent > old.sent { sent += Double(current.sent - old.sent) }
        }

        let rate = Rate(received: received / elapsed, sent: sent / elapsed)
        baseline = (counters, now)
        latest = rate
        return .rate(rate)
    }

    private mutating func restart(_ counters: [String: Counters], _ now: Date) -> Result {
        baseline = (counters, now)
        latest = nil
        return .measuring
    }
}
