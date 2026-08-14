import Foundation
import Darwin

public final class NetworkProvider: StatProvider {
    private let lock = NSLock()
    private var previous: (down: Double, up: Double, time: Date)?
    private var rates: (down: Double, up: Double) = (0, 0)

    public init() {
        _ = sampleRates()
    }

    public var stats: [StatID] { [.networkDown, .networkUp] }

    public func read(_ id: StatID) -> StatReading {
        let sample = sampleRates() ?? (0, 0)
        switch id {
        case .networkDown: return StatReading(compact: Format.networkThroughput(sample.down))
        case .networkUp: return StatReading(compact: Format.networkThroughput(sample.up))
        default: return .unavailable
        }
    }

    private func sampleRates() -> (down: Double, up: Double)? {
        lock.lock(); defer { lock.unlock() }

        guard let totals = Self.cumulativeBytes() else { return nil }
        let now = Date()
        defer { previous = (totals.down, totals.up, now) }

        guard let previous else { return (0, 0) }
        let elapsed = now.timeIntervalSince(previous.time)
        guard elapsed > 0.1 else { return rates }

        // Counters reset when an interface goes down, so clamp at zero rather
        // than reporting a negative rate.
        rates = (
            down: max(0, totals.down - previous.down) / elapsed,
            up: max(0, totals.up - previous.up) / elapsed
        )
        return rates
    }

    private static func cumulativeBytes() -> (down: Double, up: Double)? {
        var addresses: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&addresses) == 0, let first = addresses else { return nil }
        defer { freeifaddrs(addresses) }

        var down = 0.0
        var up = 0.0

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let interface = pointer.pointee

            // if_data lives on the AF_LINK entry; other address families for the
            // same interface would double-count.
            guard interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK) else { continue }

            let name = String(cString: interface.ifa_name)
            // Loopback and virtual interfaces aren't real network traffic.
            guard !name.hasPrefix("lo"), !name.hasPrefix("gif"), !name.hasPrefix("stf"),
                  !name.hasPrefix("bridge"), !name.hasPrefix("utun") else { continue }

            guard let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            down += Double(data.pointee.ifi_ibytes)
            up += Double(data.pointee.ifi_obytes)
        }

        return (down, up)
    }
}
