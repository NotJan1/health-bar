import Foundation
import Darwin

public final class NetworkProvider: StatProvider {
    private let lock = NSLock()
    private var meter = RateMeter()

    public init() {
        _ = sampleRates()
    }

    public var stats: [StatID] { [.networkDown, .networkUp] }

    public func read(_ id: StatID) -> StatReading {
        switch id {
        case .networkDown: return readRate(\.received)
        case .networkUp: return readRate(\.sent)
        default: return .unavailable
        }
    }

    private func readRate(_ direction: KeyPath<RateMeter.Rate, Double>) -> StatReading {
        switch sampleRates() {
        case .failed: return .unavailable
        case .measuring: return .measuring
        case .rate(let rate): return StatReading(compact: Format.networkThroughput(rate[keyPath: direction]))
        }
    }

    private func sampleRates() -> RateMeter.Result {
        lock.lock(); defer { lock.unlock() }
        return meter.update(Self.cumulativeBytes())
    }

    /// Lifetime byte counters per physical interface.
    ///
    /// Read through the interface MIB because it is the only source that gives
    /// this app the full 64-bit counters. `getifaddrs` is 32-bit by design, and
    /// macOS truncates the nominally 64-bit `NET_RT_IFLIST2` to 32 bits for
    /// third-party processes (measured: 2,293,838,848 where `netstat` showed
    /// 45,243,512,181). Either way each 4 GB wrap read as zero traffic.
    static func cumulativeBytes() -> [String: RateMeter.Counters]? {
        guard let interfaces = if_nameindex() else { return nil }
        defer { if_freenameindex(interfaces) }

        var totals: [String: RateMeter.Counters] = [:]
        var entry = interfaces
        while entry.pointee.if_index != 0, let rawName = entry.pointee.if_name {
            defer { entry += 1 }

            let name = String(cString: rawName)
            guard !isVirtual(name) else { continue }

            var mib: [Int32] = [
                CTL_NET, PF_LINK, NETLINK_GENERIC, IFMIB_IFDATA,
                Int32(entry.pointee.if_index), IFDATA_GENERAL
            ]
            var data = ifmibdata()
            var size = MemoryLayout<ifmibdata>.size
            guard sysctl(&mib, UInt32(mib.count), &data, &size, nil, 0) == 0 else { continue }

            totals[name] = .init(
                received: data.ifmd_data.ifi_ibytes, sent: data.ifmd_data.ifi_obytes
            )
        }
        return totals.isEmpty ? nil : totals
    }

    /// Loopback and virtual interfaces aren't real network traffic, or repeat
    /// what a physical interface already counted.
    private static func isVirtual(_ name: String) -> Bool {
        ["lo", "gif", "stf", "bridge", "utun"].contains { name.hasPrefix($0) }
    }
}
